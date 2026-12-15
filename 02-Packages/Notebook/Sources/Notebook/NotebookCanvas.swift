import Foundation
import Formula

/// A point in the device-independent coordinate plane owned by a Notebook page.
public struct NotebookCanvasPoint: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws {
        guard x.isFinite, y.isFinite else { throw NotebookCanvasError.invalidGeometry }
        self.x = x
        self.y = y
    }

    private enum CodingKeys: String, CodingKey { case x, y }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(x: values.decode(Double.self, forKey: .x),
                          y: values.decode(Double.self, forKey: .y))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .x, in: values,
                debugDescription: "Notebook canvas points must contain finite coordinates.")
        }
    }

    fileprivate func validate() throws { _ = try Self(x: x, y: y) }
}

/// Shared page-space transform. Local object coordinates are normalized to a unit square;
/// width and height scale them into page units before rotation and translation.
public struct NotebookCanvasTransform: Hashable, Codable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let rotationRadians: Double

    public init(x: Double, y: Double, width: Double, height: Double, rotationRadians: Double = 0) throws {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite,
              width > 0, height > 0, rotationRadians.isFinite else {
            throw NotebookCanvasError.invalidGeometry
        }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotationRadians = rotationRadians
    }

    public func pagePoint(fromLocal point: NotebookCanvasPoint) throws -> NotebookCanvasPoint {
        let cosine = cos(rotationRadians)
        let sine = sin(rotationRadians)
        return try NotebookCanvasPoint(
            x: x + point.x * width * cosine - point.y * height * sine,
            y: y + point.x * width * sine + point.y * height * cosine
        )
    }

    public func localPoint(fromPage point: NotebookCanvasPoint) throws -> NotebookCanvasPoint {
        let dx = point.x - x
        let dy = point.y - y
        let cosine = cos(rotationRadians)
        let sine = sin(rotationRadians)
        return try NotebookCanvasPoint(x: (dx * cosine + dy * sine) / width,
                                       y: (-dx * sine + dy * cosine) / height)
    }

    private enum CodingKeys: String, CodingKey { case x, y, width, height, rotationRadians }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(x: values.decode(Double.self, forKey: .x),
                          y: values.decode(Double.self, forKey: .y),
                          width: values.decode(Double.self, forKey: .width),
                          height: values.decode(Double.self, forKey: .height),
                          rotationRadians: values.decode(Double.self, forKey: .rotationRadians))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .width, in: values,
                debugDescription: "Notebook canvas transforms require finite origins and rotation with positive finite dimensions.")
        }
    }

    /// Axis-aligned page-space bounds of the transformed local unit square.
    public func pageBounds() throws -> NotebookCanvasBounds {
        let corners = try [
            NotebookCanvasPoint(x: 0, y: 0), NotebookCanvasPoint(x: 1, y: 0),
            NotebookCanvasPoint(x: 0, y: 1), NotebookCanvasPoint(x: 1, y: 1),
        ].map(pagePoint(fromLocal:))
        return try NotebookCanvasBounds(
            minX: corners.map(\.x).min()!, minY: corners.map(\.y).min()!,
            maxX: corners.map(\.x).max()!, maxY: corners.map(\.y).max()!
        )
    }
}

/// Finite axis-aligned bounds in Notebook page coordinates.
public struct NotebookCanvasBounds: Hashable, Codable, Sendable {
    public let minX: Double
    public let minY: Double
    public let maxX: Double
    public let maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) throws {
        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite,
              (maxX - minX).isFinite, (maxY - minY).isFinite,
              minX <= maxX, minY <= maxY else { throw NotebookCanvasError.invalidGeometry }
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }

    public func contains(_ point: NotebookCanvasPoint, tolerance: Double = 0) throws -> Bool {
        guard tolerance.isFinite, tolerance >= 0 else { throw NotebookCanvasError.invalidGeometry }
        let lowerX = minX - tolerance, upperX = maxX + tolerance
        let lowerY = minY - tolerance, upperY = maxY + tolerance
        guard lowerX.isFinite, upperX.isFinite, lowerY.isFinite, upperY.isFinite else {
            throw NotebookCanvasError.invalidGeometry
        }
        return point.x >= lowerX && point.x <= upperX && point.y >= lowerY && point.y <= upperY
    }

    private enum CodingKeys: String, CodingKey { case minX, minY, maxX, maxY }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(minX: values.decode(Double.self, forKey: .minX),
                          minY: values.decode(Double.self, forKey: .minY),
                          maxX: values.decode(Double.self, forKey: .maxX),
                          maxY: values.decode(Double.self, forKey: .maxY))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .minX, in: values,
                debugDescription: "Notebook canvas bounds require finite ordered minima and maxima with finite extents.")
        }
    }
}

public struct NotebookCanvasColor: Hashable, Codable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) throws {
        guard [red, green, blue, alpha].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw NotebookCanvasError.invalidStyle
        }
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    private enum CodingKeys: String, CodingKey { case red, green, blue, alpha }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(red: values.decode(Double.self, forKey: .red),
                          green: values.decode(Double.self, forKey: .green),
                          blue: values.decode(Double.self, forKey: .blue),
                          alpha: values.decode(Double.self, forKey: .alpha))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .red, in: values,
                debugDescription: "Notebook canvas color channels must be finite values in the closed unit interval.")
        }
    }

    fileprivate func validate() throws { _ = try Self(red: red, green: green, blue: blue, alpha: alpha) }
}

/// Size-bounded monochrome tip stored with the author’s stroke.
public struct NotebookBrushTip: Hashable, Codable, Sendable {
    public let width: Int
    public let height: Int
    public let spacingPercent: Int
    public let alpha: Data

    public init(width: Int, height: Int, spacingPercent: Int, alpha: Data) throws {
        guard (1...128).contains(width), (1...128).contains(height), (1...1000).contains(spacingPercent),
              alpha.count == width * height else { throw NotebookCanvasError.invalidStyle }
        self.width = width; self.height = height; self.spacingPercent = spacingPercent; self.alpha = alpha
    }

    private enum CodingKeys: String, CodingKey { case width, height, spacingPercent, alpha }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(width: values.decode(Int.self, forKey: .width),
                      height: values.decode(Int.self, forKey: .height),
                      spacingPercent: values.decode(Int.self, forKey: .spacingPercent),
                      alpha: values.decode(Data.self, forKey: .alpha))
    }
}

public struct NotebookCanvasStrokeStyle: Hashable, Codable, Sendable {
    public let color: NotebookCanvasColor
    public let width: Double
    public let opacity: Double
    public let brush: NotebookBrushKind
    public let tip: NotebookBrushTip?

    public init(color: NotebookCanvasColor, width: Double, opacity: Double = 1, brush: NotebookBrushKind = .pen,
                tip: NotebookBrushTip? = nil) throws {
        guard width.isFinite, width > 0, opacity.isFinite, (0...1).contains(opacity) else {
            throw NotebookCanvasError.invalidStyle
        }
        try color.validate()
        self.color = color; self.width = width; self.opacity = opacity; self.brush = brush; self.tip = tip
    }

    private enum CodingKeys: String, CodingKey { case color, width, opacity, brush, tip }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(color: values.decode(NotebookCanvasColor.self, forKey: .color),
                          width: values.decode(Double.self, forKey: .width),
                          opacity: values.decode(Double.self, forKey: .opacity),
                          brush: values.decode(NotebookBrushKind.self, forKey: .brush),
                          tip: values.decodeIfPresent(NotebookBrushTip.self, forKey: .tip))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .width, in: values,
                debugDescription: "Notebook stroke style requires a finite positive width and unit opacity.")
        }
    }
}

public enum NotebookBrushKind: String, Hashable, Codable, Sendable { case pen, highlighter }

public struct NotebookCanvasFillStyle: Hashable, Codable, Sendable {
    public let color: NotebookCanvasColor?
    public let opacity: Double
    public init(color: NotebookCanvasColor? = nil, opacity: Double = 1) throws {
        guard opacity.isFinite, (0...1).contains(opacity) else { throw NotebookCanvasError.invalidStyle }
        try color?.validate()
        self.color = color; self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey { case color, opacity }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(color: values.decodeIfPresent(NotebookCanvasColor.self, forKey: .color),
                          opacity: values.decode(Double.self, forKey: .opacity))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .opacity, in: values,
                debugDescription: "Notebook fill opacity must be a finite value in the closed unit interval.")
        }
    }
}

public struct NotebookPageBackground: Hashable, Codable, Sendable {
    public let color: NotebookCanvasColor
    public let grid: NotebookGridConfiguration?
    public init(color: NotebookCanvasColor, grid: NotebookGridConfiguration? = nil) {
        self.color = color; self.grid = grid
    }
    public static var plain: Self { try! Self(color: NotebookCanvasColor(red: 1, green: 1, blue: 1)) }
}

public struct NotebookGridConfiguration: Hashable, Codable, Sendable {
    public let kind: NotebookGridKind
    public let spacing: Double
    public let color: NotebookCanvasColor
    public init(kind: NotebookGridKind, spacing: Double, color: NotebookCanvasColor) throws {
        guard spacing.isFinite, spacing > 0 else { throw NotebookCanvasError.invalidGeometry }
        try color.validate()
        self.kind = kind; self.spacing = spacing; self.color = color
    }

    private enum CodingKeys: String, CodingKey { case kind, spacing, color }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(kind: values.decode(NotebookGridKind.self, forKey: .kind),
                          spacing: values.decode(Double.self, forKey: .spacing),
                          color: values.decode(NotebookCanvasColor.self, forKey: .color))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .spacing, in: values,
                debugDescription: "Notebook grid spacing must be finite and positive with a valid color.")
        }
    }
}
public enum NotebookGridKind: String, Hashable, Codable, Sendable { case lines, dots, isometric }

public struct NotebookTextStyle: Hashable, Codable, Sendable {
    public let fontFamily: String?
    public let pointSize: Double
    public let color: NotebookCanvasColor
    public let bold: Bool
    public let italic: Bool
    public let underline: Bool
    public init(fontFamily: String? = nil, pointSize: Double = 16, color: NotebookCanvasColor, bold: Bool = false, italic: Bool = false, underline: Bool = false) throws {
        guard pointSize.isFinite, pointSize > 0 else { throw NotebookCanvasError.invalidStyle }
        try color.validate()
        self.fontFamily = fontFamily; self.pointSize = pointSize; self.color = color
        self.bold = bold; self.italic = italic; self.underline = underline
    }

    private enum CodingKeys: String, CodingKey { case fontFamily, pointSize, color, bold, italic, underline }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(fontFamily: values.decodeIfPresent(String.self, forKey: .fontFamily),
                          pointSize: values.decode(Double.self, forKey: .pointSize),
                          color: values.decode(NotebookCanvasColor.self, forKey: .color),
                          bold: values.decode(Bool.self, forKey: .bold),
                          italic: values.decode(Bool.self, forKey: .italic),
                          underline: values.decode(Bool.self, forKey: .underline))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .pointSize, in: values,
                debugDescription: "Notebook text style requires a finite positive size and valid color.")
        }
    }
}
public struct NotebookTextRun: Hashable, Codable, Sendable {
    public let text: String
    public let style: NotebookTextStyle?
    public init(text: String, style: NotebookTextStyle? = nil) { self.text = text; self.style = style }
}
public struct NotebookTextParagraph: Hashable, Codable, Sendable {
    public let runs: [NotebookTextRun]
    public let listKind: NotebookTextListKind?
    public let formula: Formula?

    public init(runs: [NotebookTextRun], listKind: NotebookTextListKind? = nil) {
        self.runs = runs; self.listKind = listKind; self.formula = nil
    }

    public init(formula: Formula) {
        self.runs = []; self.listKind = nil; self.formula = formula
    }

    private enum CodingKeys: String, CodingKey { case runs, listKind, formula }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let runs = try values.decode([NotebookTextRun].self, forKey: .runs)
        let listKind = try values.decodeIfPresent(NotebookTextListKind.self, forKey: .listKind)
        if let formula = try values.decodeIfPresent(Formula.self, forKey: .formula) {
            guard runs.isEmpty, listKind == nil else {
                throw DecodingError.dataCorruptedError(forKey: .formula, in: values,
                    debugDescription: "A Notebook formula paragraph cannot also contain text runs or a list marker.")
            }
            self.init(formula: formula)
        } else {
            self.init(runs: runs, listKind: listKind)
        }
    }

    public func insertingRun(_ run: NotebookTextRun, at index: Int) throws -> Self {
        guard formula == nil, (0...runs.count).contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = runs
        next.insert(run, at: index)
        return Self(runs: next, listKind: listKind)
    }

    public func replacingRun(at index: Int, with run: NotebookTextRun) throws -> Self {
        guard formula == nil, runs.indices.contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = runs
        next[index] = run
        return Self(runs: next, listKind: listKind)
    }

    public func removingRun(at index: Int) throws -> Self {
        guard formula == nil, runs.indices.contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = runs
        next.remove(at: index)
        return Self(runs: next, listKind: listKind)
    }
}
public enum NotebookTextListKind: String, Hashable, Codable, Sendable { case unordered, ordered }
public struct NotebookTextContent: Hashable, Codable, Sendable {
    public static let maximumMarkdownBytes = 256 * 1024
    public let paragraphs: [NotebookTextParagraph]
    public let markdownSource: String?
    /// A reversible editing restriction, not a file permission or a placement lock.
    public let isEditingLocked: Bool

    public init(paragraphs: [NotebookTextParagraph]) {
        self.init(paragraphs: paragraphs, source: nil, isLocked: false)
    }

    public init(markdownSource: String) throws {
        guard markdownSource.utf8.count <= Self.maximumMarkdownBytes else { throw NotebookCanvasError.invalidTextContent }
        self.init(paragraphs: [], source: markdownSource, isLocked: false)
    }

    private init(paragraphs: [NotebookTextParagraph], source: String?, isLocked: Bool) {
        self.paragraphs = paragraphs
        self.markdownSource = source
        self.isEditingLocked = isLocked
    }

    fileprivate func settingEditingLocked(_ locked: Bool) -> Self {
        .init(paragraphs: paragraphs, source: markdownSource, isLocked: locked)
    }

    fileprivate func copyingWithParagraphs(_ paragraphs: [NotebookTextParagraph]) -> Self {
        .init(paragraphs: paragraphs, source: markdownSource, isLocked: isEditingLocked)
    }

    private enum CodingKeys: String, CodingKey { case paragraphs, markdownSource, isEditingLocked }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(paragraphs, forKey: .paragraphs)
        try values.encodeIfPresent(markdownSource, forKey: .markdownSource)
        if isEditingLocked { try values.encode(true, forKey: .isEditingLocked) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let paragraphs = try container.decode([NotebookTextParagraph].self, forKey: .paragraphs)
        let source = try container.decodeIfPresent(String.self, forKey: .markdownSource)
        if let source {
            guard paragraphs.isEmpty, source.utf8.count <= Self.maximumMarkdownBytes else {
                throw NotebookCanvasError.invalidTextContent
            }
        }
        let locked = container.contains(.isEditingLocked) ? try container.decode(Bool.self, forKey: .isEditingLocked) : false
        self.init(paragraphs: paragraphs, source: source, isLocked: locked)
    }

    public func insertingParagraph(_ paragraph: NotebookTextParagraph, at index: Int) throws -> Self {
        guard !isEditingLocked else { throw NotebookCanvasError.textEditingLocked }
        guard markdownSource == nil, (0...paragraphs.count).contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = paragraphs
        next.insert(paragraph, at: index)
        return Self(paragraphs: next)
    }

    public func replacingParagraph(at index: Int, with paragraph: NotebookTextParagraph) throws -> Self {
        guard !isEditingLocked else { throw NotebookCanvasError.textEditingLocked }
        guard markdownSource == nil, paragraphs.indices.contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = paragraphs
        next[index] = paragraph
        return Self(paragraphs: next)
    }

    public func removingParagraph(at index: Int) throws -> Self {
        guard !isEditingLocked else { throw NotebookCanvasError.textEditingLocked }
        guard markdownSource == nil, paragraphs.indices.contains(index) else { throw NotebookCanvasError.textIndexOutOfBounds }
        var next = paragraphs
        next.remove(at: index)
        return Self(paragraphs: next)
    }
}

public struct NotebookHandwritingContent: Hashable, Codable, Sendable {
    public let strokes: [NotebookStyledStroke]
    public init(strokes: [NotebookStyledStroke]) throws {
        guard Set(strokes.map(\.id)).count == strokes.count else { throw NotebookCanvasError.duplicateIdentity }
        self.strokes = strokes
    }

    private enum CodingKeys: String, CodingKey { case strokes }

    public func appendingStroke(_ stroke: NotebookStyledStroke) throws -> Self {
        guard !strokes.contains(where: { $0.id == stroke.id }) else {
            throw NotebookCanvasError.duplicateIdentity
        }
        return try Self(strokes: strokes + [stroke])
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do { try self.init(strokes: values.decode([NotebookStyledStroke].self, forKey: .strokes)) }
        catch {
            throw DecodingError.dataCorruptedError(forKey: .strokes, in: values,
                debugDescription: "Notebook handwriting content contains duplicate stroke identities.")
        }
    }

    public func replacingStroke(_ stroke: NotebookStyledStroke) throws -> Self {
        guard let index = strokes.firstIndex(where: { $0.id == stroke.id }) else {
            throw NotebookCanvasError.strokeNotFound(stroke.id)
        }
        var next = strokes
        next[index] = stroke
        return try Self(strokes: next)
    }

    public func movingStroke(id: UUID, by delta: NotebookCanvasPoint) throws -> Self {
        guard let stroke = strokes.first(where: { $0.id == id }) else { throw NotebookCanvasError.strokeNotFound(id) }
        let points = try stroke.points.map {
            try NotebookStrokePoint(x: $0.x + delta.x, y: $0.y + delta.y,
                                    timestamp: $0.timestamp, pressure: $0.pressure)
        }
        return try replacingStroke(NotebookStyledStroke(id: stroke.id, points: points,
            style: stroke.style, order: stroke.order, groupID: stroke.groupID))
    }

    public func transformingStroke(id: UUID, around pivot: NotebookCanvasPoint, scale: Double = 1,
                                   rotationRadians: Double = 0, translation: NotebookCanvasPoint) throws -> Self {
        guard let stroke = strokes.first(where: { $0.id == id }) else { throw NotebookCanvasError.strokeNotFound(id) }
        guard scale.isFinite, scale > 0, rotationRadians.isFinite else { throw NotebookCanvasError.invalidGeometry }
        let cosine = cos(rotationRadians)
        let sine = sin(rotationRadians)
        let points = try stroke.points.map { point -> NotebookStrokePoint in
            let dx = point.x - pivot.x
            let dy = point.y - pivot.y
            return try NotebookStrokePoint(
                x: pivot.x + scale * (dx * cosine - dy * sine) + translation.x,
                y: pivot.y + scale * (dx * sine + dy * cosine) + translation.y,
                timestamp: point.timestamp, pressure: point.pressure
            )
        }
        return try replacingStroke(NotebookStyledStroke(id: stroke.id, points: points,
            style: stroke.style, order: stroke.order, groupID: stroke.groupID))
    }

    public func transformingStrokes(ids: Set<UUID>, around pivot: NotebookCanvasPoint,
                                    scale: Double = 1, rotationRadians: Double = 0,
                                    translation: NotebookCanvasPoint) throws -> Self {
        guard !ids.isEmpty, Set(strokes.map(\.id)).isSuperset(of: ids) else {
            throw NotebookCanvasError.invalidObjectOrder
        }
        var candidate = self
        for id in ids {
            candidate = try candidate.transformingStroke(id: id, around: pivot, scale: scale,
                rotationRadians: rotationRadians, translation: translation)
        }
        return candidate
    }

    public func transformingGroup(_ groupID: UUID, around pivot: NotebookCanvasPoint,
                                  scale: Double = 1, rotationRadians: Double = 0,
                                  translation: NotebookCanvasPoint) throws -> Self {
        let ids = Set(strokes.filter { $0.groupID == groupID }.map(\.id))
        guard !ids.isEmpty else { throw NotebookCanvasError.invalidObjectOrder }
        return try transformingStrokes(ids: ids, around: pivot, scale: scale,
                                       rotationRadians: rotationRadians, translation: translation)
    }

    public func copyingStroke(id: UUID, as newID: UUID = UUID()) throws -> Self {
        guard let index = strokes.firstIndex(where: { $0.id == id }) else { throw NotebookCanvasError.strokeNotFound(id) }
        guard !strokes.contains(where: { $0.id == newID }) else { throw NotebookCanvasError.duplicateIdentity }
        let maximumOrder = strokes.map(\.order).max() ?? -1
        let (order, overflow) = maximumOrder.addingReportingOverflow(1)
        guard !overflow else { throw NotebookCanvasError.invalidStroke }
        let source = strokes[index]
        let copy = try NotebookStyledStroke(id: newID, points: source.points, style: source.style, order: order)
        var next = strokes
        next.insert(copy, at: index + 1)
        return try Self(strokes: next)
    }

    public func removingStroke(id: UUID) throws -> Self {
        guard strokes.contains(where: { $0.id == id }) else { throw NotebookCanvasError.strokeNotFound(id) }
        return try Self(strokes: strokes.filter { $0.id != id })
    }

    public func removingGroup(_ groupID: UUID) throws -> Self {
        let kept = strokes.filter { $0.groupID != groupID }
        guard kept.count != strokes.count else { throw NotebookCanvasError.invalidObjectOrder }
        return try Self(strokes: kept)
    }

    public func strokeIDs(inGroup groupID: UUID) -> [UUID] {
        strokes.filter { $0.groupID == groupID }.map(\.id)
    }

    public func settingGroup(_ groupID: UUID?, forStrokeIDs ids: Set<UUID>) throws -> Self {
        guard !ids.isEmpty, Set(strokes.map(\.id)).isSuperset(of: ids) else {
            throw NotebookCanvasError.invalidObjectOrder
        }
        let updated = try strokes.map { stroke in
            guard ids.contains(stroke.id) else { return stroke }
            return try NotebookStyledStroke(id: stroke.id, points: stroke.points, style: stroke.style,
                                            order: stroke.order, groupID: groupID)
        }
        return try Self(strokes: updated)
    }
}
public struct NotebookStyledStroke: Hashable, Codable, Sendable {
    public let id: UUID
    public let points: [NotebookStrokePoint]
    public let style: NotebookCanvasStrokeStyle
    public let order: Int
    public let groupID: UUID?
    public init(id: UUID = UUID(), points: [NotebookStrokePoint], style: NotebookCanvasStrokeStyle,
                order: Int, groupID: UUID? = nil) throws {
        guard !points.isEmpty, order >= 0,
              zip(points, points.dropFirst()).allSatisfy({ $0.timestamp <= $1.timestamp }) else {
            throw NotebookCanvasError.invalidStroke
        }
        _ = try NotebookStroke(id: id, points: points)
        _ = try NotebookCanvasStrokeStyle(color: style.color, width: style.width,
                                          opacity: style.opacity, brush: style.brush)
        self.id = id; self.points = points; self.style = style; self.order = order; self.groupID = groupID
    }

    private enum CodingKeys: String, CodingKey { case id, points, style, order, groupID }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(id: values.decode(UUID.self, forKey: .id),
                          points: values.decode([NotebookStrokePoint].self, forKey: .points),
                          style: values.decode(NotebookCanvasStrokeStyle.self, forKey: .style),
                          order: values.decode(Int.self, forKey: .order),
                          groupID: values.decodeIfPresent(UUID.self, forKey: .groupID))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .points, in: values,
                debugDescription: "Notebook styled strokes must have points in timestamp order and a nonnegative order.")
        }
    }
}

/// Incremental value builder for one in-progress pen/highlighter gesture. The host owns
/// gesture capture and may publish `stroke` snapshots for preview before committing the final value.
public struct NotebookStrokeCapture: Sendable {
    public let id: UUID
    public let style: NotebookCanvasStrokeStyle
    public let order: Int
    public let groupID: UUID?
    public private(set) var points: [NotebookStrokePoint]

    public init(id: UUID = UUID(), firstPoint: NotebookStrokePoint,
                style: NotebookCanvasStrokeStyle, order: Int, groupID: UUID? = nil) throws {
        _ = try NotebookStyledStroke(id: id, points: [firstPoint], style: style, order: order, groupID: groupID)
        self.id = id
        self.style = style
        self.order = order
        self.groupID = groupID
        points = [firstPoint]
    }

    public mutating func append(_ point: NotebookStrokePoint) throws {
        guard points.last.map({ $0.timestamp <= point.timestamp }) ?? false else {
            throw NotebookCanvasError.invalidStroke
        }
        _ = try NotebookStrokePoint(x: point.x, y: point.y, timestamp: point.timestamp, pressure: point.pressure)
        points.append(point)
    }

    public func stroke() throws -> NotebookStyledStroke {
        try NotebookStyledStroke(id: id, points: points, style: style, order: order, groupID: groupID)
    }
}

public enum NotebookShapeKind: String, Hashable, Codable, Sendable { case line, polyline, triangle, rectangle, ellipse, circle, arrow }
public struct NotebookShapeContent: Hashable, Codable, Sendable {
    public let kind: NotebookShapeKind
    public let points: [NotebookCanvasPoint]
    public let stroke: NotebookCanvasStrokeStyle
    public let fill: NotebookCanvasFillStyle?
    public init(kind: NotebookShapeKind, points: [NotebookCanvasPoint], stroke: NotebookCanvasStrokeStyle, fill: NotebookCanvasFillStyle? = nil) throws {
        switch kind {
        case .line, .arrow:
            guard points.count == 2, points[0] != points[1] else { throw NotebookCanvasError.invalidShape }
        case .polyline:
            guard points.count >= 2,
                  zip(points, points.dropFirst()).contains(where: { $0.0 != $0.1 }) else {
                throw NotebookCanvasError.invalidShape
            }
        case .triangle:
            guard points.count == 3 else { throw NotebookCanvasError.invalidShape }
            let abX = points[1].x - points[0].x
            let abY = points[1].y - points[0].y
            let acX = points[2].x - points[0].x
            let acY = points[2].y - points[0].y
            let doubledArea = abX * acY - abY * acX
            guard doubledArea.isFinite, doubledArea != 0 else {
                throw NotebookCanvasError.invalidShape
            }
        case .rectangle, .ellipse:
            guard points.count == 2,
                  points[0].x != points[1].x, points[0].y != points[1].y else {
                throw NotebookCanvasError.invalidShape
            }
        case .circle:
            guard points.count == 2, points[0] != points[1] else { throw NotebookCanvasError.invalidShape }
        }
        for point in points { try point.validate() }
        self.kind = kind; self.points = points; self.stroke = stroke; self.fill = fill
    }

    private enum CodingKeys: String, CodingKey { case kind, points, stroke, fill }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(kind: values.decode(NotebookShapeKind.self, forKey: .kind),
                          points: values.decode([NotebookCanvasPoint].self, forKey: .points),
                          stroke: values.decode(NotebookCanvasStrokeStyle.self, forKey: .stroke),
                          fill: values.decodeIfPresent(NotebookCanvasFillStyle.self, forKey: .fill))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: values,
                debugDescription: "Notebook shape geometry and styles must satisfy their construction invariants.")
        }
    }
}

public enum NotebookMediaKind: String, Hashable, Codable, Sendable { case image, pdf, audio, video, webpage }
public struct NotebookMediaMetadata: Hashable, Codable, Sendable {
    public let originalWidth: Double?
    public let originalHeight: Double?
    public let mediaType: String?
    public let title: String?
    /// One-based page selection for a rendered PDF object. Nil means the original default page.
    public let pdfPageNumber: Int?
    public init(originalWidth: Double? = nil, originalHeight: Double? = nil,
                mediaType: String? = nil, title: String? = nil, pdfPageNumber: Int? = nil) throws {
        guard originalWidth.map({ $0.isFinite && $0 > 0 }) ?? true,
              originalHeight.map({ $0.isFinite && $0 > 0 }) ?? true else { throw NotebookCanvasError.invalidGeometry }
        guard pdfPageNumber.map({ $0 > 0 }) ?? true else { throw NotebookCanvasError.invalidGeometry }
        self.originalWidth = originalWidth; self.originalHeight = originalHeight
        self.mediaType = mediaType; self.title = title; self.pdfPageNumber = pdfPageNumber
    }

    private enum CodingKeys: String, CodingKey { case originalWidth, originalHeight, mediaType, title, pdfPageNumber }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(originalWidth: values.decodeIfPresent(Double.self, forKey: .originalWidth),
                          originalHeight: values.decodeIfPresent(Double.self, forKey: .originalHeight),
                          mediaType: values.decodeIfPresent(String.self, forKey: .mediaType),
                          title: values.decodeIfPresent(String.self, forKey: .title),
                          pdfPageNumber: values.decodeIfPresent(Int.self, forKey: .pdfPageNumber))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .originalWidth, in: values,
                debugDescription: "Notebook media dimensions and PDF page numbers must be positive when present.")
        }
    }
}
public struct NotebookMediaResource: Hashable, Codable, Sendable {
    public let id: UUID
    public let kind: NotebookMediaKind
    public let reference: NotebookResourceReference
    public let access: NotebookResourceAccess
    public let metadata: NotebookMediaMetadata
    public init(id: UUID = UUID(), kind: NotebookMediaKind, reference: NotebookResourceReference, access: NotebookResourceAccess, metadata: NotebookMediaMetadata) {
        self.id = id; self.kind = kind; self.reference = reference; self.access = access; self.metadata = metadata
    }
}
public enum NotebookResourceAccess: String, Hashable, Codable, Sendable { case embedded, linked, hostManaged }

public struct NotebookTableCell: Hashable, Codable, Sendable {
    public let text: String
    public let formula: Formula?
    public init(text: String = "", formula: Formula? = nil) { self.text = text; self.formula = formula }
}
public struct NotebookTableContent: Hashable, Codable, Sendable {
    public let rows: [[NotebookTableCell]]
    /// Optional origin label; never used as a path or an open-file instruction.
    public let sourceName: String?

    public init(rows: [[NotebookTableCell]], sourceName: String? = nil) throws {
        guard !rows.isEmpty, rows.allSatisfy({ $0.count == rows[0].count }), rows[0].count > 0 else { throw NotebookCanvasError.invalidTable }
        self.rows = rows
        self.sourceName = sourceName
    }

    public var rowCount: Int { rows.count }
    public var columnCount: Int { rows.first?.count ?? 0 }

    public func insertingRow(_ cells: [NotebookTableCell], at index: Int) throws -> Self {
        guard (0...rows.count).contains(index) else { throw NotebookCanvasError.tableIndexOutOfBounds }
        guard cells.count == columnCount else { throw NotebookCanvasError.invalidTable }
        var next = rows
        next.insert(cells, at: index)
        return try Self(rows: next, sourceName: sourceName)
    }

    public func removingRow(at index: Int) throws -> Self {
        guard rows.indices.contains(index) else { throw NotebookCanvasError.tableIndexOutOfBounds }
        guard rows.count > 1 else { throw NotebookCanvasError.invalidTable }
        var next = rows
        next.remove(at: index)
        return try Self(rows: next, sourceName: sourceName)
    }

    public func insertingColumn(_ cells: [NotebookTableCell], at index: Int) throws -> Self {
        guard (0...columnCount).contains(index) else { throw NotebookCanvasError.tableIndexOutOfBounds }
        guard cells.count == rowCount else { throw NotebookCanvasError.invalidTable }
        let next = rows.enumerated().map { rowIndex, row -> [NotebookTableCell] in
            var updated = row
            updated.insert(cells[rowIndex], at: index)
            return updated
        }
        return try Self(rows: next, sourceName: sourceName)
    }

    public func removingColumn(at index: Int) throws -> Self {
        guard (0..<columnCount).contains(index) else { throw NotebookCanvasError.tableIndexOutOfBounds }
        guard columnCount > 1 else { throw NotebookCanvasError.invalidTable }
        let next = rows.map { row in
            var updated = row
            updated.remove(at: index)
            return updated
        }
        return try Self(rows: next, sourceName: sourceName)
    }

    public func replacingCell(atRow row: Int, column: Int, with cell: NotebookTableCell) throws -> Self {
        guard rows.indices.contains(row), rows[row].indices.contains(column) else {
            throw NotebookCanvasError.tableIndexOutOfBounds
        }
        var next = rows
        next[row][column] = cell
        return try Self(rows: next, sourceName: sourceName)
    }

    private enum CodingKeys: String, CodingKey { case rows, sourceName }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do { try self.init(rows: values.decode([[NotebookTableCell]].self, forKey: .rows),
                           sourceName: values.decodeIfPresent(String.self, forKey: .sourceName)) }
        catch {
            throw DecodingError.dataCorruptedError(forKey: .rows, in: values,
                debugDescription: "Notebook tables must contain at least one row and column with a rectangular shape.")
        }
    }
}

public struct NotebookMindMapNode: Hashable, Codable, Sendable {
    public let id: UUID
    public let parentID: UUID?
    public let text: String
    public let position: NotebookCanvasPoint
    public init(id: UUID = UUID(), parentID: UUID? = nil, text: String, position: NotebookCanvasPoint) {
        self.id = id; self.parentID = parentID; self.text = text; self.position = position
    }
}
public struct NotebookMindMapContent: Hashable, Codable, Sendable {
    public let nodes: [NotebookMindMapNode]
    public init(nodes: [NotebookMindMapNode]) throws {
        let ids = Set(nodes.map(\.id))
        guard ids.count == nodes.count,
              nodes.allSatisfy({ $0.parentID == nil || ids.contains($0.parentID!) }),
              !Self.hasCycle(nodes) else { throw NotebookCanvasError.invalidMindMap }
        for node in nodes { try node.position.validate() }
        self.nodes = nodes
    }

    public func insertingNode(_ node: NotebookMindMapNode) throws -> Self {
        guard !nodes.contains(where: { $0.id == node.id }) else { throw NotebookCanvasError.duplicateIdentity }
        return try Self(nodes: nodes + [node])
    }

    public func replacingNode(_ node: NotebookMindMapNode) throws -> Self {
        guard let index = nodes.firstIndex(where: { $0.id == node.id }) else {
            throw NotebookCanvasError.mindMapNodeNotFound(node.id)
        }
        var next = nodes
        next[index] = node
        return try Self(nodes: next)
    }

    public func movingNode(id: UUID, to position: NotebookCanvasPoint) throws -> Self {
        guard let node = nodes.first(where: { $0.id == id }) else {
            throw NotebookCanvasError.mindMapNodeNotFound(id)
        }
        return try replacingNode(NotebookMindMapNode(id: node.id, parentID: node.parentID,
            text: node.text, position: position))
    }

    /// Removes the requested node and all descendants so no child is left with a missing parent.
    public func removingSubtree(id rootID: UUID) throws -> Self {
        guard nodes.contains(where: { $0.id == rootID }) else {
            throw NotebookCanvasError.mindMapNodeNotFound(rootID)
        }
        var children: [UUID: [UUID]] = [:]
        for node in nodes {
            if let parentID = node.parentID { children[parentID, default: []].append(node.id) }
        }
        var removed: Set<UUID> = [rootID]
        var queue = [rootID]
        var cursor = 0
        while cursor < queue.count {
            for childID in children[queue[cursor]] ?? [] where removed.insert(childID).inserted {
                queue.append(childID)
            }
            cursor += 1
        }
        return try Self(nodes: nodes.filter { !removed.contains($0.id) })
    }

    private enum CodingKeys: String, CodingKey { case nodes }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do { try self.init(nodes: values.decode([NotebookMindMapNode].self, forKey: .nodes)) }
        catch {
            throw DecodingError.dataCorruptedError(forKey: .nodes, in: values,
                debugDescription: "Notebook mind maps must have unique identities, existing parents and no cycles.")
        }
    }
    private static func hasCycle(_ nodes: [NotebookMindMapNode]) -> Bool {
        let parents = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.parentID) })
        var completed = Set<UUID>()
        for startID in parents.keys where !completed.contains(startID) {
            var path = Set<UUID>()
            var cursor: UUID? = startID
            while let id = cursor, !completed.contains(id) {
                guard path.insert(id).inserted else { return true }
                cursor = parents[id] ?? nil
            }
            completed.formUnion(path)
        }
        return false
    }
}

public enum NotebookCanvasObjectContent: Hashable, Codable, Sendable {
    case text(NotebookTextContent)
    case formula(Formula)
    case handwriting(NotebookHandwritingContent)
    case shape(NotebookShapeContent)
    case media(NotebookMediaResource)
    case embeddedCalculator(NotebookModuleInstanceID)
    case table(NotebookTableContent)
    case mindMap(NotebookMindMapContent)
}

public struct NotebookCanvasObject: Hashable, Codable, Sendable {
    public let id: UUID
    public let transform: NotebookCanvasTransform
    public let zIndex: Int
    public let groupID: UUID?
    public let content: NotebookCanvasObjectContent
    public init(id: UUID = UUID(), transform: NotebookCanvasTransform, zIndex: Int = 0, groupID: UUID? = nil, content: NotebookCanvasObjectContent) {
        self.id = id; self.transform = transform; self.zIndex = zIndex; self.groupID = groupID; self.content = content
    }
    public func moving(to transform: NotebookCanvasTransform) -> Self {
        Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID, content: content)
    }

    /// Changes only the page-space layer value, preserving identity, geometry, group, and payload.
    public func settingZIndex(_ zIndex: Int) -> Self {
        Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID, content: content)
    }

    public func replacingHandwriting(_ handwriting: NotebookHandwritingContent) throws -> Self {
        guard case .handwriting = content else { throw NotebookCanvasError.invalidStroke }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .handwriting(handwriting))
    }

    public var isTextEditingLocked: Bool {
        guard case .text(let text) = content else { return false }
        return text.isEditingLocked
    }

    public func settingTextEditingLocked(_ locked: Bool) throws -> Self {
        guard case .text(let text) = content else { throw NotebookCanvasError.invalidTextContent }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .text(text.settingEditingLocked(locked)))
    }

    public func replacingText(_ text: NotebookTextContent) throws -> Self {
        guard case .text = content else { throw NotebookCanvasError.invalidTextContent }
        guard !isTextEditingLocked else { throw NotebookCanvasError.textEditingLocked }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .text(text))
    }

    public func replacingFormula(_ formula: Formula) throws -> Self {
        guard case .formula = content else { throw NotebookCanvasError.invalidFormulaContent }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .formula(formula))
    }

    func replacingTable(_ table: NotebookTableContent) throws -> Self {
        guard case .table = content else { throw NotebookCanvasError.invalidTable }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .table(table))
    }

    func replacingMindMap(_ mindMap: NotebookMindMapContent) throws -> Self {
        guard case .mindMap = content else { throw NotebookCanvasError.invalidMindMap }
        return Self(id: id, transform: transform, zIndex: zIndex, groupID: groupID,
                    content: .mindMap(mindMap))
    }

    func applyingSelectionTransform(around anchor: NotebookCanvasPoint, scale: Double,
                                    rotationRadians: Double, translation: NotebookCanvasPoint) throws -> Self {
        guard scale.isFinite, scale > 0, rotationRadians.isFinite else {
            throw NotebookCanvasError.invalidGeometry
        }
        let dx = transform.x - anchor.x
        let dy = transform.y - anchor.y
        let cosine = cos(rotationRadians)
        let sine = sin(rotationRadians)
        let nextTransform = try NotebookCanvasTransform(
            x: anchor.x + scale * (dx * cosine - dy * sine) + translation.x,
            y: anchor.y + scale * (dx * sine + dy * cosine) + translation.y,
            width: transform.width * scale,
            height: transform.height * scale,
            rotationRadians: transform.rotationRadians + rotationRadians
        )
        return moving(to: nextTransform)
    }

    func copiedContent(moduleInstanceIDMap: [NotebookModuleInstanceID: NotebookModuleInstanceID]) throws -> NotebookCanvasObjectContent {
        switch content {
        case .text(let value):
            if value.markdownSource != nil { return .text(value) }
            return .text(value.copyingWithParagraphs(try value.paragraphs.map { paragraph in
                guard let formula = paragraph.formula else { return paragraph }
                return .init(formula: try Formula(content: formula.content))
            }))
        case .formula(let value): return .formula(try Formula(content: value.content))
        case .handwriting(let ink):
            var groupMap: [UUID: UUID] = [:]
            let copies = try ink.strokes.map { stroke in
                let copiedGroup = stroke.groupID.map { sourceID -> UUID in
                    if let mapped = groupMap[sourceID] { return mapped }
                    let mapped = UUID(); groupMap[sourceID] = mapped; return mapped
                }
                return try NotebookStyledStroke(points: stroke.points, style: stroke.style,
                                                order: stroke.order, groupID: copiedGroup)
            }
            return .handwriting(try NotebookHandwritingContent(strokes: copies))
        case .shape(let value): return .shape(value)
        case .media(let value):
            return .media(NotebookMediaResource(kind: value.kind, reference: value.reference,
                access: value.access, metadata: value.metadata))
        case .embeddedCalculator(let instanceID):
            guard let mapped = moduleInstanceIDMap[instanceID] else {
                throw NotebookCanvasError.missingCalculatorCopy(instanceID)
            }
            return .embeddedCalculator(mapped)
        case .table(let table):
            return .table(try NotebookTableContent(rows: table.rows.map { row in
                try row.map { cell in
                    NotebookTableCell(text: cell.text, formula: try cell.formula.map { try Formula(content: $0.content) })
                }
            }, sourceName: table.sourceName))
        case .mindMap(let map):
            let idMap = Dictionary(uniqueKeysWithValues: map.nodes.map { ($0.id, UUID()) })
            return .mindMap(try NotebookMindMapContent(nodes: map.nodes.map { node in
                guard let id = idMap[node.id] else { throw NotebookCanvasError.invalidMindMap }
                return NotebookMindMapNode(id: id, parentID: node.parentID.flatMap { idMap[$0] },
                                           text: node.text, position: node.position)
            }))
        }
    }

    fileprivate func validate() throws {
        _ = try NotebookCanvasTransform(x: transform.x, y: transform.y, width: transform.width,
                                        height: transform.height, rotationRadians: transform.rotationRadians)
        switch content {
        case .text(let text):
            for paragraph in text.paragraphs {
                if paragraph.formula != nil, (!paragraph.runs.isEmpty || paragraph.listKind != nil) {
                    throw NotebookCanvasError.invalidTextContent
                }
                for run in paragraph.runs {
                    if let style = run.style {
                        _ = try NotebookTextStyle(fontFamily: style.fontFamily, pointSize: style.pointSize,
                                                  color: style.color, bold: style.bold, italic: style.italic,
                                                  underline: style.underline)
                    }
                }
            }
        case .formula:
            break
        case .handwriting(let ink):
            guard Set(ink.strokes.map(\.id)).count == ink.strokes.count else { throw NotebookCanvasError.duplicateIdentity }
            for stroke in ink.strokes {
                _ = try NotebookStroke(id: stroke.id, points: stroke.points)
                _ = try NotebookCanvasStrokeStyle(color: stroke.style.color, width: stroke.style.width,
                                                  opacity: stroke.style.opacity, brush: stroke.style.brush)
                _ = try NotebookStyledStroke(id: stroke.id, points: stroke.points, style: stroke.style,
                                             order: stroke.order, groupID: stroke.groupID)
            }
        case .shape(let shape):
            _ = try NotebookShapeContent(kind: shape.kind, points: shape.points, stroke: shape.stroke, fill: shape.fill)
        case .media(let media):
            guard !media.reference.provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !media.reference.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NotebookWorkspaceError.invalidResourceReference
            }
            guard media.kind == .pdf || media.metadata.pdfPageNumber == nil else {
                throw NotebookCanvasError.invalidGeometry
            }
            _ = try NotebookMediaMetadata(originalWidth: media.metadata.originalWidth,
                                          originalHeight: media.metadata.originalHeight,
                                          mediaType: media.metadata.mediaType, title: media.metadata.title,
                                          pdfPageNumber: media.metadata.pdfPageNumber)
        case .embeddedCalculator:
            break
        case .table(let table):
            _ = try NotebookTableContent(rows: table.rows)
        case .mindMap(let mindMap):
            _ = try NotebookMindMapContent(nodes: mindMap.nodes)
            for node in mindMap.nodes { try node.position.validate() }
        }
    }

    private enum CodingKeys: String, CodingKey { case id, transform, zIndex, groupID, content }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try Self(
            id: values.decode(UUID.self, forKey: .id),
            transform: values.decode(NotebookCanvasTransform.self, forKey: .transform),
            zIndex: values.decode(Int.self, forKey: .zIndex),
            groupID: values.decodeIfPresent(UUID.self, forKey: .groupID),
            content: values.decode(NotebookCanvasObjectContent.self, forKey: .content)
        )
        do { try decoded.validate() }
        catch {
            throw DecodingError.dataCorruptedError(forKey: .content, in: values,
                debugDescription: "Notebook canvas object contains invalid geometry, style, or payload structure.")
        }
        self = decoded
    }
}

public enum NotebookCanvasError: Error, Equatable, Sendable {
    case invalidGeometry, invalidStyle, invalidStroke, invalidShape, invalidTextContent, invalidFormulaContent
    case staleFormulaBasis, invalidFormulaEditResult, textIndexOutOfBounds, invalidTable, invalidMindMap
    case tableIndexOutOfBounds, mindMapNodeNotFound(UUID), textEditingLocked
    case duplicateIdentity, objectNotFound(UUID), strokeNotFound(UUID), invalidObjectOrder, invalidCanvasObjectCopyMapping, eraseIndexOutOfBounds
    case missingCalculatorCopy(NotebookModuleInstanceID)
}

/// Immutable page-canvas object collection. Callers submit candidates through Document for history.
public struct NotebookCanvas: Hashable, Codable, Sendable {
    public let objects: [NotebookCanvasObject]
    public let background: NotebookPageBackground
    public var resourceReferences: [NotebookResourceReference] {
        var seen = Set<NotebookResourceReference>()
        return objects.compactMap { object -> NotebookResourceReference? in
            guard case .media(let media) = object.content, seen.insert(media.reference).inserted else { return nil }
            return media.reference
        }
    }
    public init(objects: [NotebookCanvasObject] = [], background: NotebookPageBackground = .plain) throws {
        guard Set(objects.map(\.id)).count == objects.count else { throw NotebookCanvasError.duplicateIdentity }
        let mediaIDs = objects.compactMap { object -> UUID? in
            guard case .media(let media) = object.content else { return nil }
            return media.id
        }
        guard Set(mediaIDs).count == mediaIDs.count else { throw NotebookCanvasError.duplicateIdentity }
        for object in objects { try object.validate() }
        try background.color.validate()
        if let grid = background.grid {
            _ = try NotebookGridConfiguration(kind: grid.kind, spacing: grid.spacing, color: grid.color)
        }
        self.objects = objects; self.background = background
    }
    public func object(id: UUID) -> NotebookCanvasObject? { objects.first { $0.id == id } }
    /// Returns objects whose transformed local unit-square frame contains a page-space point.
    /// Results preserve canvas array order; the host chooses overlap ranking and content-specific hit rules.
    public func objects(containingPagePoint point: NotebookCanvasPoint) throws -> [NotebookCanvasObject] {
        try objects.filter { object in
            let localPoint = try object.transform.localPoint(fromPage: point)
            return (0...1).contains(localPoint.x) && (0...1).contains(localPoint.y)
        }
    }
    public func objectIDs(inGroup groupID: UUID) -> [UUID] {
        objects.filter { $0.groupID == groupID }.map(\.id)
    }
    public func inserting(_ object: NotebookCanvasObject, at index: Int? = nil) throws -> Self {
        guard !objects.contains(where: { $0.id == object.id }) else { throw NotebookCanvasError.duplicateIdentity }
        let insertion = index ?? objects.count
        guard (0...objects.count).contains(insertion) else { throw NotebookCanvasError.invalidObjectOrder }
        var next = objects; next.insert(object, at: insertion)
        return try Self(objects: next, background: background)
    }
    public func replacing(_ object: NotebookCanvasObject) throws -> Self {
        guard let index = objects.firstIndex(where: { $0.id == object.id }) else { throw NotebookCanvasError.objectNotFound(object.id) }
        if case .text(let prior) = objects[index].content, prior.isEditingLocked {
            guard case .text(let proposed) = object.content,
                  prior == proposed.settingEditingLocked(true) else { throw NotebookCanvasError.textEditingLocked }
        }
        var next = objects; next[index] = object
        return try Self(objects: next, background: background)
    }
    public func moving(id: UUID, to index: Int) throws -> Self {
        guard let source = objects.firstIndex(where: { $0.id == id }) else { throw NotebookCanvasError.objectNotFound(id) }
        guard (0..<objects.count).contains(index) else { throw NotebookCanvasError.invalidObjectOrder }
        var next = objects; let object = next.remove(at: source); next.insert(object, at: index)
        return try Self(objects: next, background: background)
    }

    public func settingZIndex(for id: UUID, to zIndex: Int) throws -> Self {
        guard let index = objects.firstIndex(where: { $0.id == id }) else {
            throw NotebookCanvasError.objectNotFound(id)
        }
        var next = objects
        next[index] = next[index].settingZIndex(zIndex)
        return try Self(objects: next, background: background)
    }
    /// Applies one uniform scale, rotation and translation to the selected object origins and bases.
    /// The caller supplies a page-space pivot; the returned value is an immutable, undoable candidate.
    public func transforming(ids: Set<UUID>, around anchor: NotebookCanvasPoint,
                             scale: Double = 1, rotationRadians: Double = 0,
                             translation: NotebookCanvasPoint) throws -> Self {
        guard !ids.isEmpty, Set(objects.map(\.id)).isSuperset(of: ids) else {
            throw NotebookCanvasError.invalidObjectOrder
        }
        let transformed = try objects.map { object in
            ids.contains(object.id)
                ? try object.applyingSelectionTransform(around: anchor, scale: scale,
                    rotationRadians: rotationRadians, translation: translation)
                : object
        }
        return try Self(objects: transformed, background: background)
    }
    public func transforming(groupID: UUID, around anchor: NotebookCanvasPoint,
                             scale: Double = 1, rotationRadians: Double = 0,
                             translation: NotebookCanvasPoint) throws -> Self {
        let ids = Set(objectIDs(inGroup: groupID))
        guard !ids.isEmpty else { throw NotebookCanvasError.invalidObjectOrder }
        return try transforming(ids: ids, around: anchor, scale: scale,
                                rotationRadians: rotationRadians, translation: translation)
    }
    public func removing(groupID: UUID) throws -> Self {
        let ids = Set(objectIDs(inGroup: groupID))
        guard !ids.isEmpty else { throw NotebookCanvasError.invalidObjectOrder }
        return try Self(objects: objects.filter { !ids.contains($0.id) }, background: background)
    }
    public func removing(id: UUID) throws -> Self {
        guard objects.contains(where: { $0.id == id }) else { throw NotebookCanvasError.objectNotFound(id) }
        return try Self(objects: objects.filter { $0.id != id }, background: background)
    }
    public func settingBackground(_ background: NotebookPageBackground) throws -> Self {
        try Self(objects: objects, background: background)
    }
    /// Removes a half-open range of stroke samples. An empty range is a no-op;
    /// otherwise the leading segment keeps the original ID and a trailing segment gets a new ID.
    /// This immutable result is undoable as one Document edit.
    public func erasingStroke(objectID: UUID, strokeID: UUID, from pointRange: Range<Int>) throws -> Self {
        guard let objectIndex = objects.firstIndex(where: { $0.id == objectID }) else {
            throw NotebookCanvasError.objectNotFound(objectID)
        }
        guard case .handwriting(let ink) = objects[objectIndex].content else {
            throw NotebookCanvasError.invalidStroke
        }
        guard let strokeIndex = ink.strokes.firstIndex(where: { $0.id == strokeID }) else {
            throw NotebookCanvasError.strokeNotFound(strokeID)
        }
        let stroke = ink.strokes[strokeIndex]
        guard pointRange.lowerBound >= 0, pointRange.upperBound <= stroke.points.count else { throw NotebookCanvasError.eraseIndexOutOfBounds }
        guard !pointRange.isEmpty else { return self }
        var nextStrokes = ink.strokes; nextStrokes.remove(at: strokeIndex)
        let before = Array(stroke.points[..<pointRange.lowerBound])
        let after = Array(stroke.points[pointRange.upperBound...])
        if !before.isEmpty { nextStrokes.insert(try NotebookStyledStroke(id: stroke.id, points: before, style: stroke.style, order: stroke.order, groupID: stroke.groupID), at: strokeIndex) }
        if !after.isEmpty {
            let (nextOrder, overflow) = stroke.order.addingReportingOverflow(1)
            guard !overflow else { throw NotebookCanvasError.invalidStroke }
            let second = try NotebookStyledStroke(points: after, style: stroke.style, order: nextOrder, groupID: stroke.groupID)
            nextStrokes.insert(second, at: min(strokeIndex + (before.isEmpty ? 0 : 1), nextStrokes.count))
        }
        let updated = NotebookCanvasObject(id: objects[objectIndex].id, transform: objects[objectIndex].transform,
            zIndex: objects[objectIndex].zIndex, groupID: objects[objectIndex].groupID,
            content: .handwriting(try NotebookHandwritingContent(strokes: nextStrokes)))
        var nextObjects = objects; nextObjects[objectIndex] = updated
        return try Self(objects: nextObjects, background: background)
    }

    /// Removes the portion of a stroke inside a circle in stroke-local coordinates.
    /// The first surviving fragment keeps the stroke ID; later fragments receive fresh IDs.
    public func erasingStroke(objectID: UUID, strokeID: UUID,
                              centeredAt center: NotebookCanvasPoint, radius: Double) throws -> Self {
        guard radius.isFinite, radius > 0 else { throw NotebookCanvasError.invalidGeometry }
        guard let objectIndex = objects.firstIndex(where: { $0.id == objectID }) else {
            throw NotebookCanvasError.objectNotFound(objectID)
        }
        guard case .handwriting(let ink) = objects[objectIndex].content else {
            throw NotebookCanvasError.invalidStroke
        }
        guard let strokeIndex = ink.strokes.firstIndex(where: { $0.id == strokeID }) else {
            throw NotebookCanvasError.strokeNotFound(strokeID)
        }
        let stroke = ink.strokes[strokeIndex]
        let fragments = try Self.strokeFragmentsOutsideCircle(stroke.points, center: center, radius: radius)
        guard fragments != [stroke.points] else { return self }

        var nextStrokes = ink.strokes
        nextStrokes.remove(at: strokeIndex)
        var nextOrder = stroke.order
        for (fragmentIndex, points) in fragments.enumerated() {
            if fragmentIndex > 0 {
                let (incremented, overflow) = nextOrder.addingReportingOverflow(1)
                guard !overflow else { throw NotebookCanvasError.invalidStroke }
                nextOrder = incremented
            }
            nextStrokes.insert(try NotebookStyledStroke(
                id: fragmentIndex == 0 ? stroke.id : UUID(), points: points,
                style: stroke.style, order: nextOrder, groupID: stroke.groupID
            ), at: min(strokeIndex + fragmentIndex, nextStrokes.count))
        }
        let updated = NotebookCanvasObject(id: objects[objectIndex].id, transform: objects[objectIndex].transform,
            zIndex: objects[objectIndex].zIndex, groupID: objects[objectIndex].groupID,
            content: .handwriting(try NotebookHandwritingContent(strokes: nextStrokes)))
        var nextObjects = objects
        nextObjects[objectIndex] = updated
        return try Self(objects: nextObjects, background: background)
    }

    private static func strokeFragmentsOutsideCircle(_ points: [NotebookStrokePoint],
                                                     center: NotebookCanvasPoint,
                                                     radius: Double) throws -> [[NotebookStrokePoint]] {
        func distanceSquared(_ point: NotebookStrokePoint) -> Double {
            let dx = point.x - center.x, dy = point.y - center.y
            return dx * dx + dy * dy
        }
        func interpolate(_ a: NotebookStrokePoint, _ b: NotebookStrokePoint, _ t: Double) throws -> NotebookStrokePoint {
            let pressure: Double? = switch (a.pressure, b.pressure) {
            case (.some(let x), .some(let y)): x + (y - x) * t
            case (.some(let x), .none): x
            case (.none, .some(let y)): y
            case (.none, .none): nil
            }
            return try NotebookStrokePoint(x: a.x + (b.x - a.x) * t,
                y: a.y + (b.y - a.y) * t,
                timestamp: a.timestamp + (b.timestamp - a.timestamp) * t,
                pressure: pressure)
        }
        func samePoint(_ a: NotebookStrokePoint, _ b: NotebookStrokePoint) -> Bool {
            a.x == b.x && a.y == b.y && a.timestamp == b.timestamp && a.pressure == b.pressure
        }

        guard let first = points.first else { return [] }
        let radiusSquared = radius * radius
        guard radiusSquared.isFinite else { throw NotebookCanvasError.invalidGeometry }
        if points.count == 1 {
            let distance = distanceSquared(first)
            guard distance.isFinite else { throw NotebookCanvasError.invalidGeometry }
            return distance > radiusSquared ? [points] : []
        }
        var fragments: [[NotebookStrokePoint]] = []
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let fx = a.x - center.x, fy = a.y - center.y
            let aa = dx * dx + dy * dy
            guard dx.isFinite, dy.isFinite, fx.isFinite, fy.isFinite, aa.isFinite else {
                throw NotebookCanvasError.invalidGeometry
            }
            var cuts = [0.0, 1.0]
            if aa > 0 {
                let bb = 2 * (fx * dx + fy * dy)
                let cc = fx * fx + fy * fy - radiusSquared
                let discriminant = bb * bb - 4 * aa * cc
                guard bb.isFinite, cc.isFinite, discriminant.isFinite else {
                    throw NotebookCanvasError.invalidGeometry
                }
                if discriminant >= 0 {
                    let root = discriminant.squareRoot()
                    let roots = [(-bb - root) / (2 * aa), (-bb + root) / (2 * aa)]
                    guard roots.allSatisfy(\.isFinite) else { throw NotebookCanvasError.invalidGeometry }
                    for t in roots where t > 0 && t < 1 {
                        cuts.append(t)
                    }
                }
            }
            cuts.sort()
            for (lower, upper) in zip(cuts, cuts.dropFirst()) where upper > lower {
                let midpoint = (lower + upper) / 2
                let mx = a.x + dx * midpoint - center.x
                let my = a.y + dy * midpoint - center.y
                let midpointDistanceSquared = mx * mx + my * my
                guard mx.isFinite, my.isFinite, midpointDistanceSquared.isFinite else {
                    throw NotebookCanvasError.invalidGeometry
                }
                guard midpointDistanceSquared > radiusSquared else { continue }
                let start = try interpolate(a, b, lower)
                let end = try interpolate(a, b, upper)
                if let lastIndex = fragments.indices.last,
                   let lastPoint = fragments[lastIndex].last, samePoint(lastPoint, start) {
                    if !samePoint(lastPoint, end) { fragments[lastIndex].append(end) }
                } else {
                    fragments.append([start, end])
                }
            }
        }
        return fragments
    }

    func copying(moduleInstanceIDMap: [NotebookModuleInstanceID: NotebookModuleInstanceID]) throws -> Self {
        var groupMap: [UUID: UUID] = [:]
        let copiedObjects = try objects.map { object -> NotebookCanvasObject in
            let groupID = object.groupID.map { oldID -> UUID in
                if let mapped = groupMap[oldID] { return mapped }
                let mapped = UUID(); groupMap[oldID] = mapped; return mapped
            }
            return NotebookCanvasObject(transform: object.transform, zIndex: object.zIndex,
                                        groupID: groupID, content: try object.copiedContent(moduleInstanceIDMap: moduleInstanceIDMap))
        }
        return try Self(objects: copiedObjects, background: background)
    }

    private enum CodingKeys: String, CodingKey { case objects, background }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(objects: values.decode([NotebookCanvasObject].self, forKey: .objects),
                          background: values.decode(NotebookPageBackground.self, forKey: .background))
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .objects, in: values,
                debugDescription: "Notebook canvas contains invalid or duplicate object state.")
        }
    }
}
