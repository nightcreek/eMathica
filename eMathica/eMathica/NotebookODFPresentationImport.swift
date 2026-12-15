import Foundation
import Notebook

/// Structural projection only: source typography, fills and theme are not imported.
nonisolated enum NotebookODFPresentationImport {
    static let maximumXMLBytes = 512 * 1024
    enum Failure: Error, Equatable { case invalidXML, tooLarge, unsupportedStructure, invalidGeometry }
    private static let namespaces = Dictionary(uniqueKeysWithValues:
        ["office", "style", "text", "draw", "presentation", "svg"].map {
            ("urn:oasis:names:tc:opendocument:xmlns:\($0 == "svg" ? "svg-compatible" : ($0 == "draw" ? "drawing" : $0)):1.0", $0)
        } + [("urn:org:documentfoundation:names:experimental:office:xmlns:loext:1.0", "loext")])

    static func parse(_ xml: Data) throws -> [NotebookPage] {
        guard xml.count <= maximumXMLBytes else { throw Failure.tooLarge }
        guard let input = String(data: xml, encoding: .utf8), !input.contains("\0"),
              !input.contains("<!DOCTYPE"), !input.contains("<!ENTITY") else { throw Failure.invalidXML }
        let reader = Reader()
        let parser = XMLParser(data: Data(input.utf8))
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let ok = parser.parse()
        if let failure = reader.failure { throw failure }
        guard ok, let root = reader.root, root.name == "office:document-content",
              ["1.2", "1.3", "1.4"].contains(root.attrs["office:version"] ?? ""),
              root.children.filter({ $0.name == "office:body" }).count == 1,
              let body = root.children.last, body.name == "office:body", body.children.count == 1,
              let presentation = body.children.first, presentation.name == "office:presentation",
              root.isWhitespace, body.isWhitespace, presentation.isWhitespace else { throw Failure.invalidXML }
        for node in root.children.dropLast() { try validateMetadata(node) }
        let nodes = presentation.children.filter { $0.name == "draw:page" }
        guard !nodes.isEmpty, nodes.count <= 32 else { throw Failure.unsupportedStructure }
        for node in presentation.children where node.name != "draw:page" {
            guard node === presentation.children.last, node.name == "presentation:settings",
                  node.empty, node.attrs == ["presentation:mouse-visible": "false"] else { throw Failure.unsupportedStructure }
        }
        return try nodes.enumerated().map { i, page in
            guard page.isWhitespace, page.children.count <= 129, page.children.filter({ $0.name == "presentation:notes" }).count <= 1,
                  Set(page.attrs.keys).isSubset(of: ["draw:name", "draw:style-name", "draw:master-page-name"]) else {
                throw Failure.unsupportedStructure
            }
            var objects: [NotebookCanvasObject] = []
            for node in page.children {
                if node.name == "presentation:notes" {
                    try validateEmptyNotes(node, pageNumber: i + 1)
                } else {
                    objects.append(try object(node, index: objects.count))
                }
            }
            return try NotebookPage(title: page.attrs["draw:name"] ?? "Slide \(i + 1)", canvas: NotebookCanvas(objects: objects))
        }
    }

    private static func validateMetadata(_ node: Node) throws {
        let allowed: Set<String>
        switch node.name {
        case "office:scripts":
            guard node.empty, node.attrs.isEmpty else { throw Failure.unsupportedStructure }
            return
        case "office:font-face-decls": allowed = ["style:font-face"]
        case "office:automatic-styles":
            allowed = ["style:style", "style:graphic-properties", "style:drawing-page-properties",
                       "style:paragraph-properties", "style:text-properties", "style:tab-stops", "style:tab-stop",
                       "text:list-style", "text:list-level-style-bullet", "style:list-level-properties",
                       "loext:char-complex-color", "loext:graphic-properties"]
        default: throw Failure.unsupportedStructure
        }
        func check(_ current: Node) throws {
            guard current.isWhitespace,
                  !current.attrs.keys.contains(where: { $0.hasSuffix(":href") }),
                  current.children.allSatisfy({ allowed.contains($0.name) }) else { throw Failure.unsupportedStructure }
            for child in current.children { try check(child) }
        }
        try check(node)
    }

    private static func validateEmptyNotes(_ node: Node, pageNumber: Int) throws {
        let geometryKeys: Set<String> = ["svg:x", "svg:y", "svg:width", "svg:height", "draw:layer",
            "draw:style-name", "draw:text-style-name", "presentation:style-name", "presentation:class"]
        guard node.isWhitespace, Set(node.attrs.keys).isSubset(of: ["draw:style-name"]),
              node.children.map(\.name) == ["draw:page-thumbnail", "draw:frame"] else { throw Failure.unsupportedStructure }
        let thumbnail = node.children[0], frame = node.children[1]
        guard thumbnail.empty, thumbnail.attrs["draw:page-number"] == String(pageNumber),
              Set(thumbnail.attrs.keys).isSubset(of: geometryKeys.union(["draw:page-number"])),
              thumbnail.attrs["presentation:class"] == "page",
              frame.isWhitespace, frame.attrs["presentation:class"] == "notes",
              frame.attrs["presentation:placeholder"] == "true",
              Set(frame.attrs.keys).isSubset(of: geometryKeys.union(["presentation:placeholder"])),
              frame.children.count == 1, frame.children[0].name == "draw:text-box",
              frame.children[0].empty, frame.children[0].attrs.isEmpty else { throw Failure.unsupportedStructure }
    }

    private static func object(_ node: Node, index: Int) throws -> NotebookCanvasObject {
        guard node.name == "draw:custom-shape", node.isWhitespace, node.attrs["draw:layer"] == "layout",
              Set(node.attrs.keys).isSubset(of: ["draw:name", "draw:layer", "draw:style-name", "draw:text-style-name",
                                                 "svg:x", "svg:y", "svg:width", "svg:height"]),
              let geometry = node.children.last, geometry.name == "draw:enhanced-geometry",
              node.children.dropLast().allSatisfy({ $0.name == "text:p" }) else { throw Failure.unsupportedStructure }
        // Recognize the exact static LibreOffice OOXML rectangle descriptor, never evaluate it.
        let known = ["draw:type": "ooxml-rect", "draw:mirror-horizontal": "false", "draw:mirror-vertical": "false",
                     "draw:glue-points": "?f0 0 0 ?f1 ?f0 ?f2 ?f3 ?f1", "draw:text-areas": "0 0 ?f3 ?f2",
                     "svg:viewBox": "0 0 0 0", "draw:enhanced-path": "M 0 0 L ?f3 0 ?f3 ?f2 0 ?f2 Z N"]
        let equations = ["logwidth/2", "logheight/2", "logheight", "logwidth"]
        guard geometry.isWhitespace, geometry.attrs == known, geometry.children.count == equations.count,
              geometry.children.enumerated().allSatisfy({ i, e in
                  e.name == "draw:equation" && e.empty &&
                  e.attrs == ["draw:name": "f\(i)", "draw:formula": equations[i]]
              }) else { throw Failure.unsupportedStructure }
        let width = try points(node.attrs["svg:width"]), height = try points(node.attrs["svg:height"])
        guard width > 0, height > 0 else { throw Failure.invalidGeometry }
        let transform = try NotebookCanvasTransform(x: points(node.attrs["svg:x"]), y: points(node.attrs["svg:y"]),
                                                    width: width, height: height)
        let rows = try node.children.dropLast().map(text)
        let content: NotebookCanvasObjectContent
        if rows.contains(where: { !$0.isEmpty }) {
            content = .text(.init(paragraphs: rows.map { .init(runs: [.init(text: $0)]) }))
        } else {
            let stroke = try NotebookCanvasStrokeStyle(color: NotebookCanvasColor(red: 0, green: 0, blue: 0), width: 1)
            content = .shape(try NotebookShapeContent(kind: .rectangle,
                points: [NotebookCanvasPoint(x: 0, y: 0), NotebookCanvasPoint(x: 1, y: 1)], stroke: stroke))
        }
        return NotebookCanvasObject(transform: transform, zIndex: index, content: content)
    }

    private static func text(_ node: Node) throws -> String {
        guard Set(node.attrs.keys).isSubset(of: ["text:style-name"]) else { throw Failure.unsupportedStructure }
        return try node.parts.map { part in
            switch part {
            case .characters(let string): return string
            case .element(let next):
                if next.name == "text:s", next.empty, next.attrs.isEmpty { return " " }
                guard next.name == "text:span" else { throw Failure.unsupportedStructure }
                return try text(next)
            }
        }.joined()
    }

    private static func points(_ value: String?) throws -> Double {
        guard let value, let factor = ["cm": 72.0 / 2.54, "mm": 7.2 / 2.54, "in": 72.0, "pt": 1.0][String(value.suffix(2))],
              let number = Double(value.dropLast(2)), abs(number * factor) <= 100_000
        else { throw Failure.invalidGeometry }
        return number * factor
    }

    private final class Node {
        enum Part { case characters(String), element(Node) }
        let name: String
        let attrs: [String: String]
        var parts: [Part] = []
        var children: [Node] { parts.compactMap { if case .element(let value) = $0 { value } else { nil } } }
        var isWhitespace: Bool { parts.allSatisfy { if case .characters(let value) = $0 { value.allSatisfy(\.isWhitespace) } else { true } } }
        var empty: Bool { children.isEmpty && isWhitespace }
        init(_ name: String, attrs: [String: String]) { self.name = name; self.attrs = attrs }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var root: Node?
        var failure: Failure?
        private var stack: [Node] = []
        private var prefixes: [String: [String]] = [:]
        private var count = 0
        func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI uri: String) {
            prefixes[prefix, default: []].append(uri)
        }
        func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) { _ = prefixes[prefix]?.popLast() }
        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI uri: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            count += 1
            guard count <= 8192, stack.count < 24 else { fail(parser, .tooLarge); return }
            var mapped: [String: String] = [:]
            for (key, value) in attributes {
                let pieces = key.split(separator: ":", maxSplits: 1)
                let prefix = pieces.count == 2 ? String(pieces[0]) : ""
                let namespace = prefixes[prefix]?.last ?? prefix
                let storage = (namespaces[namespace] ?? "{\(namespace)}") + ":" + String(pieces.last ?? "")
                guard mapped.updateValue(value, forKey: storage) == nil else { fail(parser, .unsupportedStructure); return }
            }
            let node = Node((namespaces[uri ?? ""] ?? "{\(uri ?? "")}") + ":" + element, attrs: mapped)
            if let parent = stack.last { parent.parts.append(.element(node)) } else { root = node }
            stack.append(node)
        }
        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            _ = stack.popLast()
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.parts.append(.characters(string)) }
        func parser(_ parser: XMLParser, foundCDATA: Data) { fail(parser, .unsupportedStructure) }
        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget: String, data: String?) { fail(parser, .unsupportedStructure) }
        private func fail(_ parser: XMLParser, _ reason: Failure) { failure = reason; parser.abortParsing() }
    }
}
