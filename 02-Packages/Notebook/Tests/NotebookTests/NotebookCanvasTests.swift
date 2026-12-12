import DocumentModel
import DocumentRuntime
import Foundation
import Formula
import Notebook
import Testing

@Suite("Notebook page canvas")
struct NotebookCanvasTests {
    private func fixture() throws -> (NotebookCanvasColor, NotebookCanvasTransform, NotebookCanvasStrokeStyle) {
        let color = try NotebookCanvasColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 0.8)
        let transform = try NotebookCanvasTransform(x: 30, y: 40, width: 200, height: 100, rotationRadians: .pi / 2)
        let style = try NotebookCanvasStrokeStyle(color: color, width: 4, opacity: 0.7, brush: .highlighter)
        return (color, transform, style)
    }

    @Test func pageCanvasRoundTripsTextFormulaShapeMediaAndSpatialState() throws {
        let (color, transform, style) = try fixture()
        let textStyle = try NotebookTextStyle(pointSize: 20, color: color, bold: true)
        let text = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "Area "), NotebookTextRun(text: "A", style: textStyle)], listKind: .ordered)
        ])))
        let formula = NotebookCanvasObject(transform: transform, content: .formula(try Formula(content: [.symbol("x")])))
        let shape = NotebookCanvasObject(transform: transform, content: .shape(try NotebookShapeContent(
            kind: .rectangle, points: [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 10, y: 5)], stroke: style
        )))
        let resource = try NotebookResourceReference(provider: "media", key: "stable-key", version: "v1")
        let media = NotebookCanvasObject(transform: transform, content: .media(NotebookMediaResource(
            kind: .image, reference: resource, access: .embedded,
            metadata: try NotebookMediaMetadata(originalWidth: 1024, originalHeight: 768, mediaType: "image/png")
        )))
        let page = try NotebookPage(title: "Canvas", canvas: NotebookCanvas(objects: [text, formula, shape, media]))
        let workspace = try NotebookWorkspace(title: "Study", pages: [page])
        let snapshot = NotebookWorkspaceSnapshot(documentID: DocumentID(), revision: .initial, content: workspace)
        let restored = try NotebookWorkspaceArchive.decodeSnapshot(NotebookWorkspaceArchive.encode(snapshot))
        let restoredObjects = restored.content.pages[0].canvas.objects
        #expect(restoredObjects.map(\.id) == [text, formula, shape, media].map(\.id))
        guard case .formula(let restoredFormula) = restoredObjects[1].content,
              case .formula(let originalFormula) = formula.content else {
            Issue.record("Expected formula objects")
            return
        }
        #expect(restoredFormula.content == originalFormula.content)
        #expect(restoredObjects[0].content == text.content)
        #expect(restoredObjects[2].content == shape.content)
        #expect(restored.content.pages[0].canvas.objects[0].transform.rotationRadians == .pi / 2)
        #expect(restoredObjects[3].content == media.content)
    }

    @Test func standaloneMediaMetadataDecodeRejectsNonPositiveDimensions() {
        let malformed = Data(#"{"originalWidth":-1,"originalHeight":0,"mediaType":"image/png"}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookMediaMetadata.self, from: malformed)
        }
    }

    @Test func standaloneCanvasStyleDecodingRejectsConstructorInvariantViolations() {
        let color = #"{"red":0,"green":0,"blue":0,"alpha":1}"#
        let malformedStyleValues: [(any Decodable.Type, String)] = [
            (NotebookCanvasColor.self, #"{"red":1.2,"green":0,"blue":0,"alpha":1}"#),
            (NotebookCanvasStrokeStyle.self, #"{"color":\#(color),"width":-1,"opacity":1,"brush":"pen"}"#),
            (NotebookCanvasFillStyle.self, #"{"color":null,"opacity":1.2}"#),
            (NotebookGridConfiguration.self, #"{"kind":"lines","spacing":0,"color":\#(color)}"#),
            (NotebookTextStyle.self, #"{"fontFamily":null,"pointSize":0,"color":\#(color),"bold":false,"italic":false,"underline":false}"#),
        ]

        for (type, json) in malformedStyleValues {
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(type, from: Data(json.utf8))
            }
        }
    }

    @Test func standaloneShapeDecodingRejectsInvalidGeometry() {
        let malformed = Data(#"{"kind":"line","points":[{"x":0,"y":0}],"stroke":{"color":{"red":0,"green":0,"blue":0,"alpha":1},"width":1,"opacity":1,"brush":"pen"},"fill":null}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookShapeContent.self, from: malformed)
        }
    }

    @Test func basicShapeKindsRequireTheirDocumentedGeometry() throws {
        let (_, _, style) = try fixture()
        let origin = try NotebookCanvasPoint(x: 0, y: 0)
        let corner = try NotebookCanvasPoint(x: 4, y: 3)
        let edge = try NotebookCanvasPoint(x: 0, y: 2)
        let triangle = try NotebookShapeContent(kind: .triangle, points: [origin, corner, edge], stroke: style)
        #expect(try JSONDecoder().decode(NotebookShapeContent.self, from: JSONEncoder().encode(triangle)) == triangle)
        #expect(try NotebookShapeContent(kind: .line, points: [origin, corner], stroke: style).kind == .line)
        #expect(try NotebookShapeContent(kind: .arrow, points: [origin, corner], stroke: style).kind == .arrow)
        #expect(try NotebookShapeContent(kind: .polyline, points: [origin, origin, corner], stroke: style).kind == .polyline)
        #expect(triangle.kind == .triangle)
        #expect(try NotebookShapeContent(kind: .rectangle, points: [origin, corner], stroke: style).kind == .rectangle)
        #expect(try NotebookShapeContent(kind: .ellipse, points: [origin, corner], stroke: style).kind == .ellipse)
        #expect(try NotebookShapeContent(kind: .circle, points: [origin, edge], stroke: style).kind == .circle)

        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .line, points: [origin], stroke: style)
        }
        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .rectangle, points: [origin, try NotebookCanvasPoint(x: 4, y: 0)], stroke: style)
        }
        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .circle, points: [origin, origin], stroke: style)
        }
        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .polyline, points: [origin, origin], stroke: style)
        }
        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .triangle, points: [origin, corner], stroke: style)
        }
        #expect(throws: NotebookCanvasError.invalidShape) {
            try NotebookShapeContent(kind: .triangle,
                points: [origin, corner, try NotebookCanvasPoint(x: 8, y: 6)], stroke: style)
        }
    }

    @Test func localAndPageCoordinateConversionsInvertRotation() throws {
        let (_, transform, _) = try fixture()
        let local = try NotebookCanvasPoint(x: 12, y: 7)
        let restored = try transform.localPoint(fromPage: transform.pagePoint(fromLocal: local))
        #expect(abs(restored.x - local.x) < 1e-10)
        #expect(abs(restored.y - local.y) < 1e-10)
    }

    @Test func rotatedCanvasTransformExposesFinitePageBoundsAndContainment() throws {
        let transform = try NotebookCanvasTransform(x: 30, y: 40, width: 200, height: 100,
                                                    rotationRadians: .pi / 2)
        let bounds = try transform.pageBounds()
        #expect(abs(bounds.minX - (-70)) < 1e-10)
        #expect(abs(bounds.minY - 40) < 1e-10)
        #expect(abs(bounds.maxX - 30) < 1e-10)
        #expect(abs(bounds.maxY - 240) < 1e-10)
        #expect(abs(bounds.width - 100) < 1e-10)
        #expect(abs(bounds.height - 200) < 1e-10)
        #expect(try bounds.contains(NotebookCanvasPoint(x: -70, y: 240)))
        #expect(try bounds.contains(NotebookCanvasPoint(x: -71, y: 100), tolerance: 1))
        #expect(try !bounds.contains(NotebookCanvasPoint(x: -71.01, y: 100), tolerance: 1))
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try bounds.contains(NotebookCanvasPoint(x: 0, y: 0), tolerance: .infinity)
        }
    }

    @Test func canvasFrameHitCandidatesUseRotatedLocalFramesAndPreservePageOrder() throws {
        let (_, _, strokeStyle) = try fixture()
        let rotated = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 0, y: 0, width: 10, height: 10,
                                                    rotationRadians: .pi / 4),
            zIndex: 4,
            content: .shape(try NotebookShapeContent(kind: .line,
                points: [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1)],
                stroke: strokeStyle))
        )
        let axisAligned = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 0, y: 0, width: 10, height: 10),
            zIndex: 0,
            content: .text(NotebookTextContent(paragraphs: []))
        )
        let page = try NotebookPage(title: "Frame hits", canvas: NotebookCanvas(objects: [rotated, axisAligned]))

        let broadPhaseOnlyPoint = try NotebookCanvasPoint(x: 7, y: 0)
        #expect(try rotated.transform.pageBounds().contains(broadPhaseOnlyPoint))
        #expect(try page.canvas.objects(containingPagePoint: broadPhaseOnlyPoint).map(\.id) == [axisAligned.id])
        #expect(try page.canvas.objects(containingPagePoint: NotebookCanvasPoint(x: 0, y: 0)).map(\.id)
            == [rotated.id, axisAligned.id])
    }

    @Test func standaloneGeometryDecodingCannotBypassConstructionInvariants() throws {
        let decoder = JSONDecoder()
        #expect(throws: DecodingError.self) {
            try decoder.decode(NotebookCanvasTransform.self,
                from: Data(#"{"x":0,"y":0,"width":0,"height":10,"rotationRadians":0}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(NotebookCanvasBounds.self,
                from: Data(#"{"minX":2,"minY":0,"maxX":1,"maxY":1}"#.utf8))
        }

        let transform = try NotebookCanvasTransform(x: 3, y: 4, width: 20, height: 10, rotationRadians: 0.2)
        #expect(try decoder.decode(NotebookCanvasTransform.self, from: JSONEncoder().encode(transform)) == transform)
        let bounds = try NotebookCanvasBounds(minX: -2, minY: 1, maxX: 5, maxY: 9)
        #expect(try decoder.decode(NotebookCanvasBounds.self, from: JSONEncoder().encode(bounds)) == bounds)
    }

    @Test func textParagraphAndRunEditsPreserveCanvasObjectIdentityAndSpatialState() throws {
        let (color, transform, _) = try fixture()
        let style = try NotebookTextStyle(pointSize: 18, color: color, bold: true)
        let first = NotebookTextParagraph(runs: [NotebookTextRun(text: "A"), NotebookTextRun(text: " = 2")])
        let list = NotebookTextParagraph(runs: [NotebookTextRun(text: "Conclusion")], listKind: .ordered)
        let originalText = NotebookTextContent(paragraphs: [first])
        let object = NotebookCanvasObject(transform: transform, zIndex: 7, groupID: UUID(),
                                          content: .text(originalText))

        let styledFirstRun = try first.replacingRun(at: 0, with: NotebookTextRun(text: "Area", style: style))
        let editedText = try originalText
            .replacingParagraph(at: 0, with: styledFirstRun)
            .insertingParagraph(list, at: 1)
            .removingParagraph(at: 1)
        let editedObject = try object.replacingText(editedText)

        #expect(editedObject.id == object.id)
        #expect(editedObject.transform == transform)
        #expect(editedObject.zIndex == 7)
        #expect(editedObject.groupID == object.groupID)
        guard case .text(let result) = editedObject.content else {
            Issue.record("Expected replacement text content")
            return
        }
        #expect(result.paragraphs == [styledFirstRun])
        #expect(try styledFirstRun.removingRun(at: 1).runs.map(\.text) == ["Area"])
        #expect(try styledFirstRun.insertingRun(NotebookTextRun(text: "^2"), at: 1).runs.map(\.text) == ["Area", "^2", " = 2"])
        #expect(throws: NotebookCanvasError.textIndexOutOfBounds) {
            try editedText.replacingParagraph(at: 3, with: list)
        }
        #expect(throws: NotebookCanvasError.invalidTextContent) {
            try NotebookCanvasObject(transform: transform, content: .formula(try Formula(content: [.symbol("x")]))).replacingText(editedText)
        }
    }

    @Test func canvasFormulaEditUsesFormulaMappingAndRejectsStaleBasis() throws {
        let formula = try Formula(content: [.symbol("x")])
        let transform = try NotebookCanvasTransform(x: 12, y: 24, width: 180, height: 64,
                                                    rotationRadians: 0.25)
        let groupID = UUID()
        let object = NotebookCanvasObject(transform: transform, zIndex: 6, groupID: groupID,
                                          content: .formula(formula))
        let page = try NotebookPage(title: "Formula", canvas: NotebookCanvas(objects: [object]))
        let insertion = try formula.position(at: FormulaAddress(location: .sequenceGap(1)))
        let edit = try formula.apply(.insert([.symbol("y")], at: insertion))

        let update = try page.replacingCanvasFormula(objectID: object.id,
            expectedBasis: formula.basis, with: edit)
        #expect(update.page.canvas.object(id: object.id)?.id == object.id)
        #expect(update.page.canvas.object(id: object.id)?.transform == transform)
        #expect(update.page.canvas.object(id: object.id)?.zIndex == 6)
        #expect(update.page.canvas.object(id: object.id)?.groupID == groupID)
        #expect(update.editResult.caret == edit.caret)
        guard case .formula(let edited)? = update.page.canvas.object(id: object.id)?.content else {
            Issue.record("Expected edited canvas Formula")
            return
        }
        #expect(edited.content == edit.formula.content)

        let otherBasis = try Formula(content: [.symbol("z")]).basis
        #expect(throws: NotebookCanvasError.staleFormulaBasis) {
            try page.replacingCanvasFormula(objectID: object.id, expectedBasis: otherBasis, with: edit)
        }
        let textObject = NotebookCanvasObject(transform: transform,
            content: .text(NotebookTextContent(paragraphs: [])))
        let textPage = try NotebookPage(title: "Text", canvas: NotebookCanvas(objects: [textObject]))
        #expect(throws: NotebookCanvasError.invalidFormulaContent) {
            try textPage.replacingCanvasFormula(objectID: textObject.id,
                expectedBasis: formula.basis, with: edit)
        }
    }

    @Test func erasureSplitsStrokeWithStableAndFreshIdentityAndCanBeUndoneBySnapshot() throws {
        let (_, transform, style) = try fixture()
        let points = try (0..<5).map { try NotebookStrokePoint(x: Double($0), y: 0, timestamp: Double($0)) }
        let stroke = try NotebookStyledStroke(points: points, style: style, order: 3)
        let object = NotebookCanvasObject(transform: transform, content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let page = try NotebookPage(title: "Ink", canvas: NotebookCanvas(objects: [object]))
        let erased = try page.erasingStroke(objectID: object.id, strokeID: stroke.id, from: 1..<4)
        guard case .handwriting(let ink)? = erased.canvas.object(id: object.id)?.content else {
            Issue.record("Expected handwriting object after erase")
            return
        }
        #expect(ink.strokes.count == 2)
        #expect(ink.strokes[0].id == stroke.id)
        #expect(ink.strokes[1].id != stroke.id)
        #expect(ink.strokes.map { $0.points.count } == [1, 1])
        #expect(page.canvas.object(id: object.id) == object) // immutable input is the undo basis
    }

    @Test func emptyPointRangeEraseIsAnImmutableNoOp() throws {
        let (_, transform, style) = try fixture()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 0, timestamp: 0),
            NotebookStrokePoint(x: 1, y: 1, timestamp: 1),
        ], style: style, order: 3)
        let object = NotebookCanvasObject(transform: transform,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let page = try NotebookPage(title: "Empty erase", canvas: NotebookCanvas(objects: [object]))

        let erasedAtStart = try page.erasingStroke(objectID: object.id, strokeID: stroke.id, from: 0..<0)
        let erasedInMiddle = try page.erasingStroke(objectID: object.id, strokeID: stroke.id, from: 1..<1)
        let erasedAtEnd = try page.erasingStroke(objectID: object.id, strokeID: stroke.id, from: 2..<2)

        #expect(erasedAtStart == page)
        #expect(erasedInMiddle == page)
        #expect(erasedAtEnd == page)
        #expect(throws: NotebookCanvasError.eraseIndexOutOfBounds) {
            try page.erasingStroke(objectID: object.id, strokeID: stroke.id, from: 3..<3)
        }
    }

    @Test func erasureReportsMissingStrokeIdentitySeparatelyFromMissingCanvasObject() throws {
        let (_, transform, style) = try fixture()
        let stroke = try NotebookStyledStroke(
            points: [NotebookStrokePoint(x: 0, y: 0, timestamp: 0)], style: style, order: 0
        )
        let object = NotebookCanvasObject(transform: transform,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let page = try NotebookPage(title: "Missing stroke", canvas: NotebookCanvas(objects: [object]))
        let missingStrokeID = UUID()

        #expect(throws: NotebookCanvasError.strokeNotFound(missingStrokeID)) {
            try page.erasingStroke(objectID: object.id, strokeID: missingStrokeID, from: 0..<0)
        }
        #expect(throws: NotebookCanvasError.strokeNotFound(missingStrokeID)) {
            try page.erasingStroke(objectID: object.id, strokeID: missingStrokeID,
                                   centeredAt: NotebookCanvasPoint(x: 0, y: 0), radius: 1)
        }
        let missingObjectID = UUID()
        #expect(throws: NotebookCanvasError.objectNotFound(missingObjectID)) {
            try page.erasingStroke(objectID: missingObjectID, strokeID: missingStrokeID, from: 0..<0)
        }
    }

    @Test func circularLocalEraseInterpolatesBoundaryAndPreservesStrokeMetadata() throws {
        let (_, transform, style) = try fixture()
        let groupID = UUID()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.2),
            NotebookStrokePoint(x: 10, y: 0, timestamp: 10, pressure: 0.8),
        ], style: style, order: 4, groupID: groupID)
        let object = NotebookCanvasObject(transform: transform,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let page = try NotebookPage(title: "Circular erase", canvas: NotebookCanvas(objects: [object]))

        let erased = try page.erasingStroke(objectID: object.id, strokeID: stroke.id,
            centeredAt: try NotebookCanvasPoint(x: 5, y: 0), radius: 2)
        guard case .handwriting(let ink)? = erased.canvas.object(id: object.id)?.content else {
            Issue.record("Expected handwriting object after circular erase")
            return
        }
        #expect(ink.strokes.count == 2)
        #expect(ink.strokes[0].id == stroke.id)
        #expect(ink.strokes[1].id != stroke.id)
        #expect(ink.strokes.map(\.order) == [4, 5])
        #expect(ink.strokes.allSatisfy { $0.groupID == groupID && $0.style == style })
        #expect(ink.strokes[0].points.map(\.x) == [0, 3])
        #expect(ink.strokes[1].points.map(\.x) == [7, 10])
        #expect(ink.strokes[0].points.map(\.timestamp) == [0, 3])
        #expect(ink.strokes[0].points.map(\.pressure) == [0.2, 0.38])
        #expect(page.canvas.object(id: object.id) == object) // the prior snapshot is the undo basis

        let unchanged = try page.erasingStroke(objectID: object.id, strokeID: stroke.id,
            centeredAt: try NotebookCanvasPoint(x: 20, y: 20), radius: 1)
        #expect(unchanged == page)
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try page.erasingStroke(objectID: object.id, strokeID: stroke.id,
                centeredAt: try NotebookCanvasPoint(x: 5, y: 0), radius: 0)
        }
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try page.erasingStroke(objectID: object.id, strokeID: stroke.id,
                centeredAt: try NotebookCanvasPoint(x: 5, y: 0), radius: .greatestFiniteMagnitude)
        }
    }

    @Test func pageStrokeEditingMovesTransformsCopiesGroupsAndRemovesByStableIdentity() throws {
        let (_, transform, style) = try fixture()
        let first = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 1, y: 0, timestamp: 1, pressure: 0.3),
            NotebookStrokePoint(x: 2, y: 0, timestamp: 2, pressure: 0.8),
        ], style: style, order: 0)
        let second = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 3, y: 4, timestamp: 3),
        ], style: style, order: 1)
        let ink = try NotebookHandwritingContent(strokes: [first, second])
        let object = NotebookCanvasObject(transform: transform, content: .handwriting(ink))
        let page = try NotebookPage(title: "Stroke edit", canvas: NotebookCanvas(objects: [object]))
        let groupID = UUID()
        let grouped = try page.settingStrokeGroup(objectID: object.id,
            strokeIDs: [first.id, second.id], to: groupID)
        let groupTransformed = try grouped.transformingStrokeGroup(objectID: object.id, groupID: groupID,
            around: try NotebookCanvasPoint(x: 0, y: 0), scale: 2,
            translation: try NotebookCanvasPoint(x: 0, y: 1))
        guard case .handwriting(let groupedInk)? = groupTransformed.canvas.object(id: object.id)?.content else {
            Issue.record("Expected handwriting group transform")
            return
        }
        #expect(groupedInk.strokes.map(\.id) == [first.id, second.id])
        #expect(groupedInk.strokes.allSatisfy { $0.groupID == groupID })
        #expect(groupedInk.strokes[0].points[0].x == 2 && groupedInk.strokes[0].points[0].y == 1)
        let groupRemoved = try groupTransformed.removingStrokeGroup(objectID: object.id, groupID: groupID)
        guard case .handwriting(let emptyInk)? = groupRemoved.canvas.object(id: object.id)?.content else {
            Issue.record("Expected handwriting object after group deletion")
            return
        }
        #expect(emptyInk.strokes.isEmpty)
        let moved = try grouped.movingStroke(objectID: object.id, strokeID: first.id,
                                             by: try NotebookCanvasPoint(x: 2, y: -1))
        let transformed = try moved.transformingStroke(objectID: object.id, strokeID: first.id,
            around: try NotebookCanvasPoint(x: 0, y: 0), scale: 2, rotationRadians: .pi / 2,
            translation: try NotebookCanvasPoint(x: 1, y: 0))
        let copied = try transformed.copyingStroke(objectID: object.id, strokeID: first.id)
        let removed = try copied.removingStroke(objectID: object.id, strokeID: second.id)

        guard case .handwriting(let result)? = removed.canvas.object(id: object.id)?.content else {
            Issue.record("Expected handwriting canvas content")
            return
        }
        #expect(result.strokes.count == 2)
        #expect(result.strokes[0].id == first.id)
        #expect(result.strokes[0].groupID == groupID)
        #expect(result.strokes[0].points.map(\.x).allSatisfy { abs($0 - 3) < 1e-12 })
        let yValues = result.strokes[0].points.map(\.y)
        #expect(abs(yValues[0] - 6) < 1e-12 && abs(yValues[1] - 8) < 1e-12)
        #expect(result.strokes[0].points.map(\.pressure) == [0.3, 0.8])
        #expect(result.strokes[1].id != first.id)
        #expect(result.strokes[1].order == 2)
        #expect(result.strokes[1].groupID == nil)
        #expect(throws: NotebookCanvasError.strokeNotFound(second.id)) {
            try removed.movingStroke(objectID: object.id, strokeID: second.id,
                                     by: try NotebookCanvasPoint(x: 1, y: 1))
        }
    }

    @Test func styledStrokeArchiveValidatesAndReadsPreGroupValues() throws {
        let (_, _, style) = try fixture()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 1, timestamp: 0),
        ], style: style, order: 0, groupID: UUID())
        let encoded = try JSONEncoder().encode(stroke)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacyObject.removeValue(forKey: "groupID")
        let legacyBytes = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacyStroke = try JSONDecoder().decode(NotebookStyledStroke.self, from: legacyBytes)
        #expect(legacyStroke.groupID == nil)

        var malformedObject = legacyObject
        malformedObject["order"] = -1
        let malformedBytes = try JSONSerialization.data(withJSONObject: malformedObject)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookStyledStroke.self, from: malformedBytes)
        }

        let content = try NotebookHandwritingContent(strokes: [stroke])
        let contentBytes = try JSONEncoder().encode(content)
        var contentObject = try #require(JSONSerialization.jsonObject(with: contentBytes) as? [String: Any])
        let strokeObject = try #require(contentObject["strokes"] as? [[String: Any]])[0]
        contentObject["strokes"] = [strokeObject, strokeObject]
        let duplicateBytes = try JSONSerialization.data(withJSONObject: contentObject)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookHandwritingContent.self, from: duplicateBytes)
        }
    }

    @Test func copyingInkObjectAllocatesFreshStrokeIdentities() throws {
        let (_, transform, style) = try fixture()
        let groupID = UUID()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0, y: 0, timestamp: 0),
            NotebookStrokePoint(x: 1, y: 1, timestamp: 1),
        ], style: style, order: 0, groupID: groupID)
        let second = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 2, y: 2, timestamp: 2),
        ], style: style, order: 1, groupID: groupID)
        let object = NotebookCanvasObject(transform: transform,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke, second])))
        let page = try NotebookPage(title: "Copy ink", canvas: NotebookCanvas(objects: [object]))
        let copied = try page.copyingCanvasObject(id: object.id)
        guard case .handwriting(let originalInk) = object.content,
              case .handwriting(let copiedInk) = copied.canvas.objects[1].content else {
            Issue.record("Expected ink objects")
            return
        }
        #expect(copied.canvas.objects[1].id != object.id)
        #expect(copiedInk.strokes[0].id != originalInk.strokes[0].id)
        #expect(copiedInk.strokes.map(\.groupID).allSatisfy { $0 == copiedInk.strokes[0].groupID })
        #expect(copiedInk.strokes[0].groupID != groupID)
    }

    @Test func pageCanvasEditsPreserveIdentityAndBatchReplacementIsAtomic() throws {
        let (_, transform, _) = try fixture()
        let first = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [])))
        let second = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [])))
        let page = try NotebookPage(title: "Edit", canvas: NotebookCanvas(objects: [first, second]))
        let copied = try page.copyingCanvasObject(id: first.id)
        #expect(copied.canvas.objects.count == 3)
        #expect(copied.canvas.objects[2].id != first.id)
        #expect(copied.canvas.objects[2].content == first.content)
        let grouped = try copied.groupingCanvasObjects([first.id, second.id], as: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!)
        #expect(grouped.canvas.objects[0].groupID == grouped.canvas.objects[1].groupID)
        #expect(throws: NotebookCanvasError.self) {
            try page.replacingCanvasObjects([first.moving(to: transform), first])
        }
    }

    @Test func changingCanvasObjectZIndexPreservesIdentityAndSpatialContent() throws {
        let (_, transform, _) = try fixture()
        let groupID = UUID()
        let first = NotebookCanvasObject(
            transform: transform, zIndex: 2, groupID: groupID,
            content: .text(NotebookTextContent(paragraphs: [
                NotebookTextParagraph(runs: [NotebookTextRun(text: "layer")])
            ]))
        )
        let second = NotebookCanvasObject(
            transform: transform, zIndex: 7,
            content: .formula(try Formula(content: [.symbol("x")]))
        )
        let page = try NotebookPage(
            title: "Layers",
            canvas: NotebookCanvas(objects: [first, second])
        )

        let raised = try page.settingCanvasObjectZIndex(id: first.id, to: 11)
        let updated = try #require(raised.canvas.object(id: first.id))
        #expect(updated.zIndex == 11)
        #expect(updated.id == first.id)
        #expect(updated.transform == first.transform)
        #expect(updated.groupID == groupID)
        #expect(updated.content == first.content)
        #expect(raised.canvas.objects.map(\.id) == [first.id, second.id])
        #expect(raised.canvas.object(id: second.id) == second)
        #expect(throws: NotebookCanvasError.self) {
            try page.settingCanvasObjectZIndex(id: UUID(), to: 0)
        }
    }

    @Test func strokeCaptureAppendsOrderedSamplesThenCommitsOneStableStroke() throws {
        let (_, transform, style) = try fixture()
        let object = NotebookCanvasObject(transform: transform,
            content: .handwriting(try NotebookHandwritingContent(strokes: [])))
        let page = try NotebookPage(title: "Capture ink", canvas: NotebookCanvas(objects: [object]))
        let strokeID = UUID(), groupID = UUID()
        var capture = try NotebookStrokeCapture(id: strokeID,
            firstPoint: NotebookStrokePoint(x: 0, y: 0, timestamp: 2, pressure: 0.1),
            style: style, order: 3, groupID: groupID)
        try capture.append(NotebookStrokePoint(x: 1, y: 1, timestamp: 2, pressure: 0.5))
        try capture.append(NotebookStrokePoint(x: 2, y: 1, timestamp: 4, pressure: 0.9))

        let stroke = try capture.stroke()
        #expect(stroke.id == strokeID)
        #expect(stroke.points.map(\.timestamp) == [2, 2, 4])
        #expect(stroke.points.map(\.pressure) == [0.1, 0.5, 0.9])
        #expect(stroke.style == style && stroke.order == 3 && stroke.groupID == groupID)
        let edited = try page.appendingStroke(objectID: object.id, stroke: stroke)
        guard case .handwriting(let ink)? = edited.canvas.object(id: object.id)?.content else {
            Issue.record("Expected captured stroke on page")
            return
        }
        #expect(ink.strokes == [stroke])
        #expect(page.canvas.object(id: object.id) == object)
        #expect(throws: NotebookCanvasError.duplicateIdentity) {
            try ink.appendingStroke(stroke)
        }
        #expect(throws: NotebookCanvasError.invalidStroke) {
            try capture.append(NotebookStrokePoint(x: 3, y: 1, timestamp: 1))
        }
    }

    @Test func multiObjectCopyRemapsSelectionIDsAndGroupsAtomically() throws {
        let (_, transform, strokeStyle) = try fixture()
        let canvasGroup = UUID()
        let strokeGroup = UUID()
        let stroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 1, y: 2, timestamp: 0),
            NotebookStrokePoint(x: 3, y: 4, timestamp: 1),
        ], style: strokeStyle, order: 0, groupID: strokeGroup)
        let ink = NotebookCanvasObject(transform: transform, groupID: canvasGroup,
            content: .handwriting(try NotebookHandwritingContent(strokes: [stroke])))
        let reference = try NotebookResourceReference(provider: "media", key: "shared")
        let media = NotebookCanvasObject(transform: transform, groupID: canvasGroup,
            content: .media(NotebookMediaResource(kind: .image, reference: reference, access: .embedded,
                                                   metadata: try NotebookMediaMetadata())))
        let page = try NotebookPage(title: "Multi-copy", canvas: NotebookCanvas(objects: [ink, media]))
        let copiedInkID = UUID(), copiedMediaID = UUID()

        let copied = try page.copyingCanvasObjects(ids: [ink.id, media.id],
            withIDs: [ink.id: copiedInkID, media.id: copiedMediaID], at: 1)
        #expect(copied.canvas.objects.map(\.id) == [ink.id, copiedInkID, copiedMediaID, media.id])
        let copiedInkObject = try #require(copied.canvas.object(id: copiedInkID))
        let copiedMediaObject = try #require(copied.canvas.object(id: copiedMediaID))
        #expect(copiedInkObject.groupID == copiedMediaObject.groupID)
        #expect(copiedInkObject.groupID != canvasGroup)
        guard case .handwriting(let copiedInk) = copiedInkObject.content,
              case .handwriting(let originalInk) = ink.content,
              case .media(let copiedMedia) = copiedMediaObject.content else {
            Issue.record("Expected copied handwriting and media objects")
            return
        }
        #expect(copiedInk.strokes[0].id != originalInk.strokes[0].id)
        #expect(copiedInk.strokes[0].groupID != strokeGroup)
        #expect(copiedMedia.reference == reference)
        #expect(page.canvas.objects.map(\.id) == [ink.id, media.id])
        #expect(throws: NotebookCanvasError.invalidCanvasObjectCopyMapping) {
            try page.copyingCanvasObjects(ids: [ink.id, media.id], withIDs: [ink.id: UUID()])
        }
    }

    @Test func multiObjectSelectionTransformComposesAroundPagePivot() throws {
        let (_, _, strokeStyle) = try fixture()
        let a = NotebookCanvasObject(transform: try NotebookCanvasTransform(x: 10, y: 20, width: 4, height: 6),
                                      zIndex: 2, content: .text(NotebookTextContent(paragraphs: [])))
        let b = NotebookCanvasObject(transform: try NotebookCanvasTransform(x: 20, y: 20, width: 5, height: 7),
                                      zIndex: 3, content: .shape(try NotebookShapeContent(kind: .line,
                                        points: [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1)],
                                        stroke: strokeStyle)))
        let untouched = NotebookCanvasObject(transform: try NotebookCanvasTransform(x: -5, y: 8, width: 2, height: 2),
                                              content: .formula(try Formula(content: [.symbol("y")])))
        let page = try NotebookPage(title: "Selection", canvas: NotebookCanvas(objects: [a, b, untouched]))
        let groupID = UUID()
        let grouped = try page.groupingCanvasObjects([a.id, b.id], as: groupID)
        let groupTransformed = try grouped.transformingCanvasGroup(groupID,
            around: try NotebookCanvasPoint(x: 10, y: 20), scale: 2,
            rotationRadians: .pi / 2, translation: try NotebookCanvasPoint(x: 1, y: -1))
        let transformed = try grouped.transformingCanvasObjects(
            ids: [a.id, b.id],
            around: try NotebookCanvasPoint(x: 10, y: 20),
            scale: 2,
            rotationRadians: .pi / 2,
            translation: try NotebookCanvasPoint(x: 1, y: -1)
        )
        let movedA = transformed.canvas.object(id: a.id)!
        let movedB = transformed.canvas.object(id: b.id)!
        #expect(movedA.transform.x == 11)
        #expect(movedA.transform.y == 19)
        #expect(movedA.transform.width == 8)
        #expect(movedA.transform.height == 12)
        #expect(abs(movedB.transform.x - 11) < 1e-12)
        #expect(abs(movedB.transform.y - 39) < 1e-12)
        #expect(movedA.id == a.id && movedB.id == b.id)
        #expect(movedA.zIndex == a.zIndex && movedB.content == b.content)
        #expect(movedA.groupID == groupID && movedB.groupID == groupID)
        #expect(groupTransformed == transformed)
        #expect(transformed.canvas.object(id: untouched.id)?.transform == untouched.transform)
        #expect(try grouped.removingCanvasGroup(groupID).canvas.objects == [untouched])
        #expect(throws: NotebookCanvasError.invalidObjectOrder) {
            try page.transformingCanvasObjects(ids: [UUID()], around: try NotebookCanvasPoint(x: 0, y: 0),
                                                translation: try NotebookCanvasPoint(x: 0, y: 0))
        }
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try page.transformingCanvasObjects(ids: [a.id], around: try NotebookCanvasPoint(x: 0, y: 0),
                                                scale: 0, translation: try NotebookCanvasPoint(x: 0, y: 0))
        }
    }

    @Test func multiObjectTransformCopyKeepsSourcesAndTransformsOnlyCopies() throws {
        let (_, _, _) = try fixture()
        let groupID = UUID()
        let first = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 10, y: 20, width: 4, height: 6),
            groupID: groupID,
            content: .text(NotebookTextContent(paragraphs: []))
        )
        let second = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 20, y: 20, width: 5, height: 7),
            groupID: groupID,
            content: .formula(try Formula(content: [.symbol("x")]))
        )
        let page = try NotebookPage(title: "Transform copy", canvas: NotebookCanvas(objects: [first, second]))
        let firstCopyID = UUID()
        let secondCopyID = UUID()

        let candidate = try page.copyingAndTransformingCanvasObjects(
            ids: [first.id, second.id],
            withIDs: [first.id: firstCopyID, second.id: secondCopyID],
            around: try NotebookCanvasPoint(x: 10, y: 20),
            scale: 2,
            rotationRadians: .pi / 2,
            translation: try NotebookCanvasPoint(x: 1, y: -1),
            at: 1
        )

        #expect(page.canvas.objects == [first, second])
        #expect(candidate.canvas.objects.map(\.id) == [first.id, firstCopyID, secondCopyID, second.id])
        let copiedFirst = try #require(candidate.canvas.object(id: firstCopyID))
        let copiedSecond = try #require(candidate.canvas.object(id: secondCopyID))
        #expect(copiedFirst.transform.x == 11)
        #expect(copiedFirst.transform.y == 19)
        #expect(copiedFirst.transform.width == 8)
        #expect(copiedFirst.transform.height == 12)
        #expect(abs(copiedSecond.transform.x - 11) < 1e-12)
        #expect(abs(copiedSecond.transform.y - 39) < 1e-12)
        #expect(copiedFirst.groupID == copiedSecond.groupID)
        #expect(copiedFirst.groupID != groupID)
        #expect(copiedFirst.id != first.id && copiedSecond.id != second.id)
        #expect(throws: NotebookCanvasError.invalidGeometry) {
            try page.copyingAndTransformingCanvasObjects(
                ids: [first.id], withIDs: [first.id: UUID()],
                around: try NotebookCanvasPoint(x: 0, y: 0), scale: 0,
                translation: try NotebookCanvasPoint(x: 0, y: 0)
            )
        }
        #expect(page.canvas.objects == [first, second])
    }

    @Test func copyingCanvasGroupCreatesOneFreshGroupCandidate() throws {
        let (_, transform, strokeStyle) = try fixture()
        let groupID = UUID()
        let first = NotebookCanvasObject(transform: transform, groupID: groupID,
            content: .text(NotebookTextContent(paragraphs: [])))
        let second = NotebookCanvasObject(transform: transform, groupID: groupID,
            content: .shape(try NotebookShapeContent(kind: .line,
                points: [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1)],
                stroke: strokeStyle)))
        let outside = NotebookCanvasObject(transform: transform,
            content: .formula(try Formula(content: [.symbol("x")])))
        let page = try NotebookPage(title: "Copy group", canvas: NotebookCanvas(objects: [first, second, outside]))
        let firstCopyID = UUID()
        let secondCopyID = UUID()

        let candidate = try page.copyingCanvasGroup(groupID,
            withIDs: [first.id: firstCopyID, second.id: secondCopyID], at: 1)

        #expect(page.canvas.objects == [first, second, outside])
        #expect(candidate.canvas.objects.map(\.id) == [first.id, firstCopyID, secondCopyID, second.id, outside.id])
        let copiedFirst = try #require(candidate.canvas.object(id: firstCopyID))
        let copiedSecond = try #require(candidate.canvas.object(id: secondCopyID))
        #expect(copiedFirst.groupID == copiedSecond.groupID)
        #expect(copiedFirst.groupID != groupID)
        #expect(candidate.canvas.object(id: outside.id) == outside)
        #expect(throws: NotebookCanvasError.invalidCanvasObjectCopyMapping) {
            try page.copyingCanvasGroup(groupID, withIDs: [first.id: UUID()])
        }
        #expect(throws: NotebookCanvasError.invalidObjectOrder) {
            try page.copyingCanvasGroup(UUID(), withIDs: [:])
        }
        #expect(page.canvas.objects == [first, second, outside])
    }

    @Test func embeddedCalculatorWindowAndInstanceAreOneWorkspaceCandidate() throws {
        let page = try NotebookPage(title: "Plane")
        let instance = try NotebookModuleInstance(
            moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1"
        )
        let object = NotebookCanvasObject(
            transform: try NotebookCanvasTransform(x: 20, y: 30, width: 300, height: 180),
            content: .embeddedCalculator(instance.id)
        )
        let initial = try NotebookWorkspace(title: "Study", pages: [page])
        let embedded = try initial.addingEmbeddedCalculator(instance, object: object, to: page.id)
        #expect(embedded.page(id: page.id)?.moduleInstanceIDs == [instance.id])
        #expect(embedded.page(id: page.id)?.canvas.object(id: object.id) == object)
        #expect(throws: NotebookWorkspaceError.self) {
            try NotebookWorkspace(title: "Invalid", pages: [
                NotebookPage(title: "Bad", canvas: NotebookCanvas(objects: [object]))
            ])
        }
    }

    @Test func copyingEmbeddedCalculatorCopiesWindowAndSharedModuleAtomically() throws {
        let page = try NotebookPage(title: "Plane")
        let instance = try NotebookModuleInstance(
            moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1"
        )
        let transform = try NotebookCanvasTransform(x: 20, y: 30, width: 300, height: 180, rotationRadians: 0.3)
        let object = NotebookCanvasObject(transform: transform, zIndex: 4, content: .embeddedCalculator(instance.id))
        let workspace = try NotebookWorkspace(title: "Study", pages: [page])
            .addingEmbeddedCalculator(instance, object: object, to: page.id)
        let copyID = NotebookModuleInstanceID()
        let moduleCopy = try NotebookModuleInstance(
            id: copyID, moduleType: instance.moduleType, moduleVersion: instance.moduleVersion,
            configuration: instance.configuration, displayConfiguration: instance.displayConfiguration,
            objectReferences: instance.objectReferences, resources: instance.resources, layout: instance.layout
        )
        let objectCopyID = UUID()

        let candidate = try workspace.copyingEmbeddedCalculator(
            objectID: object.id, as: objectCopyID, moduleCopy: moduleCopy
        )

        #expect(workspace.moduleInstances == [instance])
        #expect(workspace.page(id: page.id)?.canvas.objects == [object])
        #expect(candidate.moduleInstances == [instance, moduleCopy])
        #expect(candidate.page(id: page.id)?.moduleInstanceIDs == [instance.id, moduleCopy.id])
        #expect(candidate.page(id: page.id)?.canvas.objects.count == 2)
        let copiedWindow = try #require(candidate.page(id: page.id)?.canvas.object(id: objectCopyID))
        #expect(copiedWindow.transform == object.transform)
        #expect(copiedWindow.zIndex == object.zIndex)
        #expect(copiedWindow.groupID == nil)
        #expect(copiedWindow.content == .embeddedCalculator(copyID))

        let mismatched = try NotebookModuleInstance(
            id: NotebookModuleInstanceID(), moduleType: instance.moduleType,
            moduleVersion: instance.moduleVersion,
            configuration: try NotebookModuleConfiguration(schemaVersion: 1, jsonPayload: Data("{\"different\":true}".utf8))
        )
        #expect(throws: NotebookWorkspaceError.invalidModuleConfiguration) {
            try workspace.copyingEmbeddedCalculator(objectID: object.id, moduleCopy: mismatched)
        }
        #expect(throws: NotebookCanvasError.invalidCanvasObjectCopyMapping) {
            try workspace.copyingEmbeddedCalculator(objectID: object.id, as: object.id, moduleCopy: moduleCopy)
        }
        #expect(workspace.page(id: page.id)?.canvas.objects == [object])
    }

    @Test func tablesAndMindMapsValidateStructure() throws {
        let cell = NotebookTableCell(text: "x")
        #expect(throws: NotebookCanvasError.self) { try NotebookTableContent(rows: [[cell], [cell, cell]]) }
        let first = NotebookMindMapNode(text: "root", position: try NotebookCanvasPoint(x: 0, y: 0))
        let second = NotebookMindMapNode(parentID: first.id, text: "child", position: try NotebookCanvasPoint(x: 1, y: 1))
        #expect(try NotebookMindMapContent(nodes: [first, second]).nodes.count == 2)
        let cycleAID = UUID(); let cycleBID = UUID()
        let cycleA = NotebookMindMapNode(id: cycleAID, parentID: cycleBID, text: "a", position: try NotebookCanvasPoint(x: 0, y: 0))
        let cycleB = NotebookMindMapNode(id: cycleBID, parentID: cycleAID, text: "b", position: try NotebookCanvasPoint(x: 1, y: 1))
        let cycled = [cycleA, cycleB]
        #expect(throws: NotebookCanvasError.self) { try NotebookMindMapContent(nodes: cycled) }
    }

    @Test func tableEditsPreserveRectangularShapeAndCanvasIdentity() throws {
        let original = try NotebookTableContent(rows: [
            [NotebookTableCell(text: "a"), NotebookTableCell(text: "b")],
            [NotebookTableCell(text: "c"), NotebookTableCell(text: "d")],
        ])
        let edited = try original
            .insertingRow([NotebookTableCell(text: "e"), NotebookTableCell(text: "f")], at: 1)
            .insertingColumn([NotebookTableCell(text: "0"), NotebookTableCell(text: "1"), NotebookTableCell(text: "2")], at: 0)
            .replacingCell(atRow: 2, column: 2, with: NotebookTableCell(text: "updated"))
        #expect(edited.rowCount == 3)
        #expect(edited.columnCount == 3)
        #expect(edited.rows[2][2].text == "updated")
        #expect(try edited.removingRow(at: 1).rowCount == 2)
        #expect(try edited.removingColumn(at: 0).columnCount == 2)
        #expect(original.rowCount == 2 && original.columnCount == 2)

        let transform = try NotebookCanvasTransform(x: 2, y: 3, width: 100, height: 80)
        let groupID = UUID()
        let object = NotebookCanvasObject(transform: transform, zIndex: 4, groupID: groupID,
                                          content: .table(original))
        let page = try NotebookPage(title: "Table", canvas: NotebookCanvas(objects: [object]))
        let changedPage = try page.replacingCanvasTable(objectID: object.id, with: edited)
        #expect(changedPage.canvas.object(id: object.id)?.id == object.id)
        #expect(changedPage.canvas.object(id: object.id)?.transform == transform)
        #expect(changedPage.canvas.object(id: object.id)?.zIndex == 4)
        #expect(changedPage.canvas.object(id: object.id)?.groupID == groupID)
        #expect(throws: NotebookCanvasError.tableIndexOutOfBounds) {
            try edited.replacingCell(atRow: 3, column: 0, with: NotebookTableCell())
        }
        #expect(throws: NotebookCanvasError.invalidTable) {
            try edited.insertingRow([NotebookTableCell()], at: 0)
        }
        #expect(throws: NotebookCanvasError.invalidTable) {
            try NotebookTableContent(rows: [[NotebookTableCell()]]).removingRow(at: 0)
        }
    }

    @Test func mindMapEditsPreserveGraphIntegrityAndCanvasIdentity() throws {
        let root = NotebookMindMapNode(text: "root", position: try NotebookCanvasPoint(x: 0, y: 0))
        let child = NotebookMindMapNode(parentID: root.id, text: "child", position: try NotebookCanvasPoint(x: 1, y: 1))
        let leaf = NotebookMindMapNode(parentID: child.id, text: "leaf", position: try NotebookCanvasPoint(x: 2, y: 2))
        let other = NotebookMindMapNode(text: "other", position: try NotebookCanvasPoint(x: 10, y: 10))
        let original = try NotebookMindMapContent(nodes: [root, child, leaf])
        let inserted = try original.insertingNode(other)
        let renamed = try inserted.replacingNode(NotebookMindMapNode(id: other.id, text: "renamed",
            position: other.position))
        let moved = try renamed.movingNode(id: leaf.id, to: NotebookCanvasPoint(x: 3, y: 4))
        let expectedLeafPosition = try NotebookCanvasPoint(x: 3, y: 4)
        #expect(moved.nodes.first(where: { $0.id == other.id })?.text == "renamed")
        #expect(moved.nodes.first(where: { $0.id == leaf.id })?.position == expectedLeafPosition)
        #expect(try moved.removingSubtree(id: child.id).nodes.map(\.id) == [root.id, other.id])
        #expect(throws: NotebookCanvasError.self) {
            try moved.movingNode(id: UUID(), to: NotebookCanvasPoint(x: 0, y: 0))
        }
        #expect(throws: NotebookCanvasError.self) {
            try moved.replacingNode(NotebookMindMapNode(id: root.id, parentID: leaf.id,
                text: "cycle", position: root.position))
        }
        #expect(original.nodes.map(\.id) == [root.id, child.id, leaf.id])

        let transform = try NotebookCanvasTransform(x: 5, y: 6, width: 200, height: 120)
        let object = NotebookCanvasObject(transform: transform, content: .mindMap(original))
        let page = try NotebookPage(title: "Mind map", canvas: NotebookCanvas(objects: [object]))
        let changedPage = try page.replacingCanvasMindMap(objectID: object.id, with: moved)
        #expect(changedPage.canvas.object(id: object.id)?.id == object.id)
        #expect(changedPage.canvas.object(id: object.id)?.transform == transform)
    }

    @Test func directTableAndMindMapDecodingCannotBypassGraphInvariants() throws {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookTableContent.self,
                from: Data(#"{"rows":[[{"text":"a"}],[{"text":"b"},{"text":"c"}]]}"#.utf8))
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(NotebookMindMapContent.self, from: Data(#"{"nodes":[{"id":"00000000-0000-0000-0000-000000000001","parentID":"00000000-0000-0000-0000-000000000002","text":"a","position":{"x":0,"y":0}},{"id":"00000000-0000-0000-0000-000000000002","parentID":"00000000-0000-0000-0000-000000000001","text":"b","position":{"x":1,"y":1}}]}"#.utf8))
        }
    }

    @Test func deepMindMapValidationAndSubtreeRemovalHandleLongChains() throws {
        let count = 10_000
        let ids = (0..<count).map { _ in UUID() }
        let nodes = try (0..<count).map { index in
            NotebookMindMapNode(
                id: ids[index],
                parentID: index == 0 ? nil : ids[index - 1],
                text: "node-\(index)",
                position: try NotebookCanvasPoint(x: Double(index), y: 0)
            )
        }
        let content = try NotebookMindMapContent(nodes: nodes)
        #expect(content.nodes.count == count)
        #expect(throws: NotebookCanvasError.invalidMindMap) {
            try content.replacingNode(NotebookMindMapNode(id: ids[0], parentID: ids[count - 1],
                text: "cycle", position: nodes[0].position))
        }
        #expect(try content.removingSubtree(id: ids[0]).nodes.isEmpty)
        #expect(try content.removingSubtree(id: ids[count / 2]).nodes.count == count / 2)
    }

    @Test func copyingPageRequiresCompleteModuleMapAndRemapsInternalIdentities() throws {
        let (_, transform, _) = try fixture()
        let page = try NotebookPage(title: "Original")
        let plane = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "plane.plot"), moduleVersion: "1")
        let audio = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "audio.library"), moduleVersion: "1")
        let window = NotebookCanvasObject(transform: transform, content: .embeddedCalculator(plane.id))
        let withPlane = try NotebookWorkspace(title: "Study", pages: [page])
            .addingEmbeddedCalculator(plane, object: window, to: page.id)
        let withAudio = try withPlane.addingModuleInstance(audio, to: page.id)
        let linked = try withAudio.addingDependency(NotebookDataDependency(
            source: .moduleInstance(plane.id), consumerInstanceID: audio.id, role: "shared expression"
        ))
        let copiedPlane = try NotebookModuleInstance(id: NotebookModuleInstanceID(), moduleType: plane.moduleType,
            moduleVersion: plane.moduleVersion, configuration: plane.configuration,
            displayConfiguration: plane.displayConfiguration)
        let copiedAudio = try NotebookModuleInstance(id: NotebookModuleInstanceID(), moduleType: audio.moduleType,
            moduleVersion: audio.moduleVersion, configuration: audio.configuration,
            displayConfiguration: audio.displayConfiguration)
        #expect(throws: NotebookWorkspaceError.self) {
            try linked.copyingPage(id: page.id, moduleCopies: [plane.id: copiedPlane])
        }
        let copy = try linked.copyingPage(id: page.id, moduleCopies: [plane.id: copiedPlane, audio.id: copiedAudio])
        let copiedPage = try #require(copy.pages.first(where: { $0.id != page.id }))
        #expect(copiedPage.id != page.id)
        #expect(copiedPage.moduleInstanceIDs == [copiedPlane.id, copiedAudio.id])
        #expect(copiedPage.canvas.objects[0].id != window.id)
        guard case .embeddedCalculator(let copiedWindowInstanceID) = copiedPage.canvas.objects[0].content else {
            Issue.record("Expected copied embedded calculator")
            return
        }
        #expect(copiedWindowInstanceID == copiedPlane.id)
        let copiedDependency = try #require(copy.dependencies.first(where: { $0.consumerInstanceID == copiedAudio.id }))
        #expect(copiedDependency.source == .moduleInstance(copiedPlane.id))
    }

    @Test func deletingPageReportsDependencyAndOnlyUnreferencedResourceCleanupCandidates() throws {
        let resource = try NotebookResourceReference(provider: "media", key: "shared")
        let mediaA = NotebookMediaResource(kind: .image, reference: resource, access: .embedded,
                                           metadata: try NotebookMediaMetadata())
        let mediaB = NotebookMediaResource(kind: .image, reference: resource, access: .embedded,
                                           metadata: try NotebookMediaMetadata())
        let transform = try NotebookCanvasTransform(x: 0, y: 0, width: 10, height: 10)
        let pageA = try NotebookPage(title: "A", canvas: NotebookCanvas(objects: [
            NotebookCanvasObject(transform: transform, content: .media(mediaA))
        ]))
        let pageB = try NotebookPage(title: "B", canvas: NotebookCanvas(objects: [
            NotebookCanvasObject(transform: transform, content: .media(mediaB))
        ]))
        let source = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "source"),
            moduleVersion: "1", resources: [resource])
        let consumer = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "consumer"), moduleVersion: "1")
        var workspace = try NotebookWorkspace(title: "Study", pages: [pageA, pageB])
            .addingModuleInstance(source, to: pageA.id)
        workspace = try workspace.addingModuleInstance(consumer, to: pageB.id)
        workspace = try workspace.addingDependency(NotebookDataDependency(
            source: .moduleInstance(source.id), consumerInstanceID: consumer.id, role: "source"
        ))
        #expect(throws: NotebookWorkspaceError.self) { try workspace.removingPageAndContents(id: pageA.id) }
        let removedA = try workspace.removingPageAndContents(id: pageA.id, dependencyPolicy: .removeIncidentDependencies)
        #expect(removedA.workspace.page(id: pageA.id) == nil)
        #expect(removedA.removedModuleInstanceIDs == [source.id])
        #expect(removedA.removedDependencyIDs.count == 1)
        #expect(removedA.unreferencedResourceCandidates.isEmpty)
        let removedB = try removedA.workspace.removingPageAndContents(id: pageB.id)
        #expect(removedB.unreferencedResourceCandidates == [resource])
        #expect(removedB.removedCanvasObjectIDs.count == 1)
    }

    @Test func resourceClosureIncludesDependencySourcesAndPageRemovalRespectsSharedUse() throws {
        let dependencyOnly = try NotebookResourceReference(provider: "fixture", key: "dependency-only")
        let shared = try NotebookResourceReference(provider: "fixture", key: "shared")
        let metadata = try NotebookMediaMetadata()
        let media = NotebookMediaResource(kind: .image, reference: shared, access: .embedded, metadata: metadata)
        let transform = try NotebookCanvasTransform(x: 0, y: 0, width: 100, height: 100)
        let consumerPage = try NotebookPage(title: "Consumer")
        let survivingPage = try NotebookPage(title: "Survivor", canvas: NotebookCanvas(objects: [
            NotebookCanvasObject(transform: transform, content: .media(media))
        ]))
        let consumer = try NotebookModuleInstance(moduleType: NotebookModuleTypeID(rawValue: "fixture.consumer"),
                                                   moduleVersion: "1")
        var workspace = try NotebookWorkspace(title: "Resources", pages: [consumerPage, survivingPage])
            .addingModuleInstance(consumer, to: consumerPage.id)
        workspace = try workspace.addingDependency(NotebookDataDependency(
            source: .resource(dependencyOnly), consumerInstanceID: consumer.id, role: "input"
        ))
        workspace = try workspace.addingDependency(NotebookDataDependency(
            source: .resource(shared), consumerInstanceID: consumer.id, role: "shared input"
        ))

        #expect(Set(workspace.allResourceReferences) == [dependencyOnly, shared])
        let removal = try workspace.removingPageAndContents(
            id: consumerPage.id, dependencyPolicy: .removeIncidentDependencies
        )
        #expect(removal.unreferencedResourceCandidates == [dependencyOnly])
        #expect(removal.workspace.allResourceReferences == [shared])
    }

    @Test func documentHistoryRetainsMediaReferencesRemovedFromCurrentWorkspace() throws {
        let reference = try NotebookResourceReference(provider: "notebook.media", key: "image-key", version: "v1")
        let transform = try NotebookCanvasTransform(x: 0, y: 0, width: 20, height: 10)
        let media = NotebookCanvasObject(transform: transform, content: .media(NotebookMediaResource(
            kind: .image, reference: reference, access: .embedded,
            metadata: try NotebookMediaMetadata(originalWidth: 20, originalHeight: 10, mediaType: "image/png")
        )))
        let page = try NotebookPage(title: "Media", canvas: NotebookCanvas(objects: [media]))
        let workspace = try NotebookWorkspace(title: "Media retention", pages: [page])
        var history = DocumentHistory(content: workspace)
        let removed = try workspace.removingPageAndContents(id: page.id).workspace
        _ = try history.commit(removed, basedOn: history.current.revision)

        #expect(history.current.content.allResourceReferences.isEmpty)
        let retainedByHistory = Set(history.retainedContents.flatMap { $0.allResourceReferences })
        #expect(retainedByHistory == [reference])
    }

    @Test func canvasEditHistoryAndWorkspaceArchiveCloseTheAuthoringLoop() throws {
        let (color, transform, style) = try fixture()
        let points = try (0..<4).map { try NotebookStrokePoint(x: Double($0) / 4, y: 0.2, timestamp: Double($0)) }
        let stroke = try NotebookStyledStroke(points: points, style: style, order: 0)
        let secondStroke = try NotebookStyledStroke(points: [
            NotebookStrokePoint(x: 0.1, y: 0.4, timestamp: 4),
            NotebookStrokePoint(x: 0.8, y: 0.4, timestamp: 5),
        ], style: style, order: 1)
        let ink = NotebookCanvasObject(transform: transform, content: .handwriting(
            try NotebookHandwritingContent(strokes: [stroke, secondStroke])))
        let formulaValue = try Formula(content: [.symbol("x")])
        let formula = NotebookCanvasObject(transform: transform, content: .formula(formulaValue))
        let text = NotebookCanvasObject(transform: transform, content: .text(NotebookTextContent(paragraphs: [
            NotebookTextParagraph(runs: [NotebookTextRun(text: "slope", style: try NotebookTextStyle(pointSize: 16, color: color))])
        ])))
        let shape = NotebookCanvasObject(transform: transform, content: .shape(try NotebookShapeContent(
            kind: .arrow, points: [try NotebookCanvasPoint(x: 0, y: 0), try NotebookCanvasPoint(x: 1, y: 1)], stroke: style
        )))
        let table = NotebookCanvasObject(transform: transform, content: .table(try NotebookTableContent(rows: [
            [NotebookTableCell(text: "n"), NotebookTableCell(text: "a_n")],
            [NotebookTableCell(text: "1"), NotebookTableCell(text: "2")],
        ])))
        let root = NotebookMindMapNode(text: "Function", position: try NotebookCanvasPoint(x: 0, y: 0))
        let child = NotebookMindMapNode(parentID: root.id, text: "slope", position: try NotebookCanvasPoint(x: 1, y: 1))
        let mindMap = NotebookCanvasObject(transform: transform,
            content: .mindMap(try NotebookMindMapContent(nodes: [root, child])))
        let mediaReference = try NotebookResourceReference(provider: "notebook.media", key: "image", version: "v1")
        let media = NotebookCanvasObject(transform: transform, content: .media(NotebookMediaResource(
            kind: .image, reference: mediaReference, access: .embedded,
            metadata: try NotebookMediaMetadata(originalWidth: 320, originalHeight: 240, mediaType: "image/png")
        )))
        let page = try NotebookPage(title: "Vector", canvas: NotebookCanvas(
            objects: [ink, formula, text, shape, table, mindMap, media]))
        var history = DocumentHistory(content: try NotebookWorkspace(title: "Study", pages: [page]))
        let erasedPage = try page.erasingStroke(objectID: ink.id, strokeID: stroke.id, from: 1..<3)
        let formulaPosition = try formulaValue.position(at: FormulaAddress(location: .sequenceGap(1)))
        let formulaEdit = try formulaValue.apply(.insert([.typedOperation(.add), .number("1")], at: formulaPosition))
        let formulaUpdate = try erasedPage.replacingCanvasFormula(objectID: formula.id,
            expectedBasis: formulaValue.basis, with: formulaEdit)
        let textParagraph = NotebookTextParagraph(runs: [NotebookTextRun(text: "gradient",
            style: try NotebookTextStyle(pointSize: 16, color: color, bold: true))])
        let editedText = NotebookTextContent(paragraphs: [textParagraph])
        var editedPage = try formulaUpdate.page.replacingCanvasObject(try text.replacingText(editedText))
        let movedShape = try #require(editedPage.canvas.object(id: shape.id))
            .moving(to: NotebookCanvasTransform(x: 80, y: 90, width: 120, height: 70, rotationRadians: 0.2))
        editedPage = try editedPage.replacingCanvasObject(movedShape)
        let editedTable = try NotebookTableContent(rows: [
            [NotebookTableCell(text: "n"), NotebookTableCell(text: "a_n")],
            [NotebookTableCell(text: "1"), NotebookTableCell(text: "2")],
            [NotebookTableCell(text: "2"), NotebookTableCell(text: "4")],
        ])
        editedPage = try editedPage.replacingCanvasTable(objectID: table.id, with: editedTable)
        let editedMap = try NotebookMindMapContent(nodes: [root,
            NotebookMindMapNode(id: child.id, parentID: root.id, text: "derivative", position: child.position)])
        let finalPage = try editedPage.replacingCanvasMindMap(objectID: mindMap.id, with: editedMap)
        let candidate = try history.current.content.replacingPage(finalPage)
        _ = try history.commit(candidate, basedOn: history.current.revision)
        let saved = NotebookWorkspaceSnapshot(documentID: history.current.documentID,
                                              revision: history.current.revision,
                                              content: history.current.content)
        let reopened = try NotebookWorkspaceArchive.decodeSnapshot(NotebookWorkspaceArchive.encode(saved))
        #expect(reopened.content.pages[0].canvas.objects.map(\.id) == [ink, formula, text, shape, table, mindMap, media].map(\.id))
        #expect(reopened.content.pages[0].canvas.object(id: shape.id)?.transform.x == 80)
        #expect(reopened.content.pages[0].canvas.object(id: media.id)?.content == media.content)
        guard case .formula(let reopenedFormula)? = reopened.content.pages[0].canvas.object(id: formula.id)?.content,
              case .text(let reopenedText)? = reopened.content.pages[0].canvas.object(id: text.id)?.content,
              case .table(let reopenedTable)? = reopened.content.pages[0].canvas.object(id: table.id)?.content,
              case .mindMap(let reopenedMap)? = reopened.content.pages[0].canvas.object(id: mindMap.id)?.content else {
            Issue.record("Expected all edited canvas payloads to restore")
            return
        }
        #expect(reopenedFormula.content == formulaEdit.formula.content)
        #expect(reopenedText.paragraphs.first?.runs.first?.text == "gradient")
        #expect(reopenedTable.rowCount == 3)
        #expect(reopenedMap.nodes.last?.text == "derivative")
        guard case .handwriting(let restoredInk)? = reopened.content.pages[0].canvas.object(id: ink.id)?.content else {
            Issue.record("Expected handwriting to restore")
            return
        }
        #expect(restoredInk.strokes.count == 3)
        let undone = try history.undo(basedOn: history.current.revision)
        #expect(undone.content.page(id: page.id)?.canvas.object(id: ink.id) == ink)
        #expect(undone.content.page(id: page.id)?.canvas.object(id: formula.id) == formula)
        #expect(undone.content.page(id: page.id)?.canvas.object(id: table.id) == table)
        let redone = try history.redo(basedOn: undone.revision)
        #expect(redone.content.page(id: page.id) == finalPage)
    }
}
