import DocumentModel
import DocumentRuntime
import Foundation
import Notebook

/// Receives already-extracted UTF-8 content.xml, not an Office file or a ZIP archive.
/// This deliberately admits only the default-style Writer text projection. A format adapter must not
/// claim success if this projection would discard an unsupported body object.
nonisolated enum NotebookODFTextImport {
    static let maximumXMLBytes = 256 * 1024

    enum Failure: Error, Equatable {
        case invalidXML, unsupportedStructure, tooLarge
    }

    enum Segment: Sendable, Equatable { case text(String), formulaMember(String) }

    static func parse(_ xml: Data) throws -> NotebookTextContent {
        let paragraphs = try parseSegments(xml, allowsFormulas: false)
        return NotebookTextContent(paragraphs: try paragraphs.map { segments in
            let text = try segments.map {
                guard case .text(let value) = $0 else { throw Failure.unsupportedStructure }
                return value
            }.joined()
            return .init(runs: [.init(text: text)])
        })
    }

    static func parseSegments(_ xml: Data, allowsFormulas: Bool) throws -> [[Segment]] {
        guard xml.count <= maximumXMLBytes else { throw Failure.tooLarge }
        guard let text = String(data: xml, encoding: .utf8), !text.contains("\0"),
              !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY") else { throw Failure.invalidXML }
        let reader = Reader(allowsFormulas: allowsFormulas)
        let parser = XMLParser(data: Data(text.utf8))
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let success = parser.parse()
        if let failure = reader.failure { throw failure }
        guard success, reader.completed, reader.stack.isEmpty, !reader.paragraphs.isEmpty else {
            throw Failure.invalidXML
        }
        return reader.paragraphs
    }

    static func insert(_ xml: Data, into session: NotebookWorkspaceEditingSession,
                       pageID: NotebookPageID, transform: NotebookCanvasTransform, zIndex: Int,
                       basedOn basis: DocumentCallbackBasis) async throws -> NotebookWorkspaceEditingState {
        let content = try parse(xml)
        try Task.checkCancellation()
        let state = await session.state()
        guard let page = state.snapshot.content.page(id: pageID) else {
            throw NotebookWorkspaceError.pageNotFound(pageID)
        }
        let object = NotebookCanvasObject(transform: transform, zIndex: zIndex, content: .text(content))
        return try await session.commit(
            state.snapshot.content.replacingPage(page.insertingCanvasObject(object)), basedOn: basis)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private static let office = "urn:oasis:names:tc:opendocument:xmlns:office:1.0"
        private static let text = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
        private static let style = "urn:oasis:names:tc:opendocument:xmlns:style:1.0"
        private static let svg = "urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"
        private static let draw = "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
        private static let fo = "urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"
        private static let link = "http://www.w3.org/1999/xlink"
        enum Node { case document, body, text, paragraph, span, space, emptyMetadata, fonts, font, sequences, sequence,
                    automaticStyles, formulaStyle, formulaProperties, frame, object, replacement }
        private let allowsFormulas: Bool
        init(allowsFormulas: Bool) { self.allowsFormulas = allowsFormulas }
        private var formulaStyles: Set<String> = []
        private var frameObject: String?
        private var sawReplacement = false
        private var formulaCount = 0
        private var segments: [Segment] = []

        private func attr(_ attributes: [String: String], _ ns: String, _ name: String) -> String? {
            attributes.first { isAttribute($0.key, in: ns, names: [name]) }?.value
        }

        private func objectDirectory(_ href: String) -> String? {
            guard href.hasPrefix("./Object ") else { return nil }
            let number = href.dropFirst("./Object ".count)
            guard (1...4).contains(number.count), number.utf8.allSatisfy({ (48...57).contains($0) })
            else { return nil }
            return String(href.dropFirst(2))
        }

        private func validLink(_ attributes: [String: String]) -> Bool {
            attributes.keys.allSatisfy { isAttribute($0, in: Self.link, names: ["href", "type", "show", "actuate"]) }
                && attr(attributes, Self.link, "type") == "simple"
                && attr(attributes, Self.link, "show") == "embed"
                && attr(attributes, Self.link, "actuate") == "onLoad"
        }
        private var prefixes: [String: [String]] = [:]
        private var containers: Set<String> = []

        func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI uri: String) {
            prefixes[prefix, default: []].append(uri)
        }

        func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) {
            _ = prefixes[prefix]?.popLast()
        }

        private func isAttribute(_ key: String, in namespace: String, names: Set<String>) -> Bool {
            let parts = key.split(separator: ":")
            guard parts.count == 2, let active = prefixes[String(parts[0])]?.last, active == namespace else { return false }
            return names.contains(String(parts[1]))
        }
        var stack: [Node] = []
        var paragraphs: [[Segment]] = []
        var failure: Failure?
        var completed = false
        private var sawBody = false
        private var sawText = false
        private var current = ""
        private var pendingSpace = false
        private var nodes = 0
        private var explicitWhitespace = 0

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI ns: String?,
                    qualifiedName name: String?, attributes: [String: String]) {
            nodes += 1
            guard nodes <= 4096, stack.count < 24 else { return abort(parser, .tooLarge) }
            let node: Node
            switch (stack.last, ns, element) {
            case (nil, Self.office, "document-content") where !completed:
                guard attributes.allSatisfy({
                    isAttribute($0.key, in: Self.office, names: ["version"]) &&
                        ["1.2", "1.3", "1.4"].contains($0.value)
                }) else { return abort(parser, .unsupportedStructure) }
                node = .document
            case (.document, Self.office, "automatic-styles") where allowsFormulas:
                guard !sawBody, containers.insert(element).inserted else { return abort(parser, .unsupportedStructure) }
                node = .automaticStyles
            case (.automaticStyles, Self.style, "style"):
                guard attributes.count == 3, let name = attr(attributes, Self.style, "name"),
                      attr(attributes, Self.style, "family") == "graphic",
                      attr(attributes, Self.style, "parent-style-name") == "Formula",
                      formulaStyles.insert(name).inserted else { return abort(parser, .unsupportedStructure) }
                node = .formulaStyle
            case (.formulaStyle, Self.style, "graphic-properties"):
                guard attributes.allSatisfy({
                    (isAttribute($0.key, in: Self.fo, names: ["margin-left", "margin-right", "margin-top", "margin-bottom"]) && $0.value == "0in")
                    || (isAttribute($0.key, in: Self.draw, names: ["ole-draw-aspect"]) && $0.value == "1")
                }) else { return abort(parser, .unsupportedStructure) }
                node = .formulaProperties
            case (.document, Self.office, "scripts"), (.document, Self.office, "automatic-styles"):
                guard !sawBody, containers.insert(element).inserted else { return abort(parser, .unsupportedStructure) }
                // These containers must be empty. No script or style subtree is skipped.
                node = .emptyMetadata
            case (.document, Self.office, "font-face-decls"):
                guard !sawBody, containers.insert(element).inserted else { return abort(parser, .unsupportedStructure) }
                node = .fonts
            case (.fonts, Self.style, "font-face"):
                guard attributes.keys.allSatisfy({
                    isAttribute($0, in: Self.style, names: ["name", "font-family-generic", "font-pitch", "font-charset"]) ||
                        isAttribute($0, in: Self.svg, names: ["font-family"])
                }) else { return abort(parser, .unsupportedStructure) }
                node = .font
            case (.document, Self.office, "body") where !sawBody:
                sawBody = true
                node = .body
            case (.body, Self.office, "text") where !sawText:
                sawText = true
                node = .text
            case (.text, Self.text, "sequence-decls"):
                guard paragraphs.isEmpty, containers.insert(element).inserted else { return abort(parser, .unsupportedStructure) }
                node = .sequences
            case (.sequences, Self.text, "sequence-decl"):
                guard attributes.keys.allSatisfy({
                    isAttribute($0, in: Self.text, names: ["name", "display-outline-level"])
                }) else { return abort(parser, .unsupportedStructure) }
                node = .sequence
            case (.text, Self.text, "p"):
                guard attributes.allSatisfy({
                    isAttribute($0.key, in: Self.text, names: ["style-name"]) && $0.value == "Standard"
                }) else { return abort(parser, .unsupportedStructure) }
                guard paragraphs.count < 256 else { return abort(parser, .tooLarge) }
                current = ""
                segments = []
                pendingSpace = false
                node = .paragraph
            case (.paragraph, Self.text, "span"), (.span, Self.text, "span"):
                node = .span
            case (.paragraph, Self.text, "s"), (.span, Self.text, "s"):
                let count: Int
                if attributes.isEmpty {
                    count = 1
                } else {
                    guard attributes.count == 1, let raw = attr(attributes, Self.text, "c"),
                          raw.utf8.allSatisfy({ (48...57).contains($0) }),
                          let parsed = Int(raw), parsed > 0 else { return abort(parser, .unsupportedStructure) }
                    guard parsed <= 4_096 else { return abort(parser, .tooLarge) }
                    count = parsed
                }
                guard appendExplicitWhitespace(String(repeating: " ", count: count), count: count) else {
                    return abort(parser, .tooLarge)
                }
                node = .space
            case (.paragraph, Self.text, "tab"), (.span, Self.text, "tab"),
                 (.paragraph, Self.text, "line-break"), (.span, Self.text, "line-break"):
                // Styled tab stops are not yet representable by Notebook's text model.
                guard attributes.isEmpty else { return abort(parser, .unsupportedStructure) }
                guard appendExplicitWhitespace(element == "tab" ? "\t" : "\n", count: 1) else {
                    return abort(parser, .tooLarge)
                }
                node = .space
            case (.paragraph, Self.draw, "frame"), (.span, Self.draw, "frame"):
                guard allowsFormulas, formulaCount < 64,
                      attr(attributes, Self.text, "anchor-type") == "as-char",
                      let style = attr(attributes, Self.draw, "style-name"), formulaStyles.contains(style),
                      attributes.keys.allSatisfy({
                          isAttribute($0, in: Self.text, names: ["anchor-type"])
                          || isAttribute($0, in: Self.draw, names: ["style-name", "name"])
                          || isAttribute($0, in: Self.svg, names: ["width", "height"])
                      }) else { return abort(parser, .unsupportedStructure) }
                flushSpace()
                if !current.isEmpty { segments.append(.text(current)); current = "" }
                frameObject = nil
                sawReplacement = false
                node = .frame
            case (.frame, Self.draw, "object"):
                guard frameObject == nil, validLink(attributes),
                      let href = attr(attributes, Self.link, "href"),
                      let dir = objectDirectory(href) else { return abort(parser, .unsupportedStructure) }
                frameObject = dir
                node = .object
            case (.frame, Self.draw, "image"):
                guard !sawReplacement, let dir = frameObject, validLink(attributes),
                      attr(attributes, Self.link, "href") == "./ObjectReplacements/\(dir)"
                else { return abort(parser, .unsupportedStructure) }
                sawReplacement = true
                node = .replacement
            default:
                return abort(parser, .unsupportedStructure)
            }
            guard [.document, .font, .sequence, .paragraph, .formulaStyle, .formulaProperties, .frame, .object, .replacement, .space].contains(node) || attributes.isEmpty else {
                return abort(parser, .unsupportedStructure)
            }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            switch stack.popLast() {
            case .paragraph:
                if !current.isEmpty || segments.isEmpty { segments.append(.text(current)) }
                paragraphs.append(segments)
            case .frame:
                guard let dir = frameObject else { return abort(parser, .unsupportedStructure) }
                segments.append(.formulaMember("\(dir)/content.xml"))
                formulaCount += 1
            case .document: completed = sawBody && sawText
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if stack.last == .paragraph || stack.last == .span {
                for scalar in string.unicodeScalars {
                    if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" {
                        pendingSpace = !current.isEmpty || !segments.isEmpty
                    } else {
                        flushSpace()
                        current.unicodeScalars.append(scalar)
                    }
                }
            } else if stack.last == .space || !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                abort(parser, .unsupportedStructure)
            }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { abort(parser, .unsupportedStructure) }
        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            abort(parser, .unsupportedStructure)
        }
        private func appendExplicitWhitespace(_ text: String, count: Int) -> Bool {
            guard explicitWhitespace + count <= 65_536 else { return false }
            explicitWhitespace += count
            flushSpace()
            current.append(text)
            return true
        }

        private func flushSpace() {
            if pendingSpace { current.append(" "); pendingSpace = false }
        }
        private func abort(_ parser: XMLParser, _ reason: Failure) {
            failure = reason
            parser.abortParsing()
        }
    }
}
