import Formula
import CanvasCore
import Foundation
import DocumentModel
import Geometry
import MathKeyboard
import MathSemantics
import Persistence
import PersistenceFileSystem
import SceneKit
import SpaceFeature
@testable import SpaceFeatureApple
import Testing

private final class SavePublicationTestLease: SpaceDocumentAccessLease, Sendable {}

@MainActor
@Test func formulaEditorHistoryDoesNotCrossExternallyReplacedFormulaContext() throws {
    let original = try SpaceSurfaceExpressionParser.parse("x").formula
    let editor = try SpaceFormulaEditorModel(formula: original)

    editor.receiveKeyboardIntent(.insertNumber("2"))
    editor.receiveKeyboardIntent(.confirm)
    let edited = editor.formula.content
    #expect(edited != original.content)
    editor.receiveKeyboardIntent(.undo)
    #expect(editor.formula.content == original.content)
    editor.receiveKeyboardIntent(.redo)
    #expect(editor.formula.content == edited)

    let replacement = try SpaceSurfaceExpressionParser.parse("y").formula
    editor.replaceFormula(replacement)
    editor.receiveKeyboardIntent(.undo)
    #expect(editor.formula.content == replacement.content)
    editor.receiveKeyboardIntent(.redo)
    #expect(editor.formula.content == replacement.content)
}

@MainActor
@Test func sharedKeyboardDecimalInputProducesAValidImplicitSurfaceFormula() throws {
    let original = try SpaceImplicitSurfaceExpressionParser.parse("x^2 + y^2 + z^2 - 1").formula
    let editor = try SpaceFormulaEditorModel(formula: original)

    editor.receiveKeyboardIntent(.insertOperator(.add))
    editor.receiveKeyboardIntent(.insertNumber("0"))
    editor.receiveKeyboardIntent(.insertOperator(.decimalPoint))
    editor.receiveKeyboardIntent(.insertNumber("2"))
    editor.receiveKeyboardIntent(.insertNumber("5"))
    editor.receiveKeyboardIntent(.confirm)

    #expect(SpaceFormulaInfixDescription.make(from: editor.formula) == "(x)^(2) + (y)^(2) + (z)^(2) - 1 + 0.25")
    let definition = try SpaceImplicitSurfaceExpressionParser.parse(editor.formula)
    #expect(definition.evaluate(xValue: 1, yValue: 0, zValue: 0) == .value(0.25))
}

@MainActor
@Test func sharedKeyboardTangentTemplateProjectsAndPlotsThroughSharedSemantics() throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertFunction(.tangent))
    editor.receiveKeyboardIntent(.insertSymbol("x"))
    editor.receiveKeyboardIntent(.confirm)

    let projection = try #require(SpaceFormulaInfixDescription.make(from: editor.formula))
    #expect(projection == "tan(x)")
    let definition = try SpaceSurfaceExpressionParser.parse(editor.formula, sourceText: projection)
    guard case .value(let value) = definition.evaluate(xValue: Double.pi / 4, yValue: 0) else {
        Issue.record("Expected the shared tangent authoring input to evaluate to a finite height.")
        return
    }
    #expect(abs(value - 1) < 1e-12)

    let grouped = try Formula(content: [.group(delimiter: .parentheses, content: editor.formula.content)])
    #expect(SpaceFormulaInfixDescription.make(from: grouped) == "tan(x)")
}

@MainActor
@Test func sharedKeyboardExponentialTemplateProjectsAndEvaluatesThroughSharedSemantics() throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertFunction(.exponential))
    editor.receiveKeyboardIntent(.insertSymbol("x"))
    editor.receiveKeyboardIntent(.confirm)

    let projection = try #require(SpaceFormulaInfixDescription.make(from: editor.formula))
    #expect(projection == "exp(x)")
    let definition = try SpaceSurfaceExpressionParser.parse(editor.formula, sourceText: projection)
    #expect(definition.evaluate(xValue: 1, yValue: 0) == .value(Foundation.exp(1)))
}

@MainActor
@Test func sharedKeyboardNaturalLogTemplateProjectsAndEvaluatesThroughSharedSemantics() throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertFunction(.naturalLog))
    editor.receiveKeyboardIntent(.insertSymbol("x"))
    editor.receiveKeyboardIntent(.confirm)

    let projection = try #require(SpaceFormulaInfixDescription.make(from: editor.formula))
    #expect(projection == "ln(x)")
    let definition = try SpaceSurfaceExpressionParser.parse(editor.formula, sourceText: projection)
    #expect(definition.evaluate(xValue: Foundation.exp(1), yValue: 0) == .value(1))
}

@MainActor
@Test func sharedKeyboardAbsoluteValueTemplateProjectsAndEvaluatesThroughSharedSemantics() throws {
    let editor = try SpaceFormulaEditorModel(formula: Formula(content: []))
    editor.receiveKeyboardIntent(.insertNamedOperation(.absoluteValue))
    editor.receiveKeyboardIntent(.insertSymbol("x"))
    editor.receiveKeyboardIntent(.confirm)

    let projection = try #require(SpaceFormulaInfixDescription.make(from: editor.formula))
    #expect(projection == "abs(x)")
    let definition = try SpaceSurfaceExpressionParser.parse(editor.formula, sourceText: projection)
    #expect(definition.evaluate(xValue: -3, yValue: 0) == .value(3))
}

@MainActor
@Test func untouchedSpaceSessionIsCleanUntilCommittedContentChanges() throws {
    let store = SpaceSpatialPointStore()

    #expect(!store.hasUnsavedChanges)
    _ = try store.addPoint(x: "1", y: "2", z: "3")
    #expect(store.hasUnsavedChanges)

    try store.undo()
    #expect(store.points.isEmpty)
    #expect(!store.hasUnsavedChanges)
}

@Test func onlyNewestPlotRequestCanPublishWhenCompletionsArriveOutOfOrder() {
    var gate = SpacePlotRequestGate()
    let olderRequest = gate.begin()
    let newerRequest = gate.begin()

    // Completion order is newer first, then older.
    let published = [newerRequest, olderRequest].filter(gate.accepts)

    #expect(published == [newerRequest])
    #expect(!gate.accepts(olderRequest))
    #expect(gate.accepts(newerRequest))
}

@Test func startingAnotherRequestInvalidatesThePreviousTicket() {
    var gate = SpacePlotRequestGate()
    let inFlightRequest = gate.begin()
    let inFlightCancellation = gate.cancellation(for: inFlightRequest)
    let requestAfterAParseFailure = gate.begin()

    #expect(inFlightCancellation?.isCancelled == true)
    #expect(!gate.accepts(inFlightRequest))
    #expect(gate.accepts(requestAfterAParseFailure))
    #expect(gate.cancellation(for: requestAfterAParseFailure)?.isCancelled == false)
}

@Test func cancellingGateInvalidatesTicketAndStopsItsWorkerToken() {
    var gate = SpacePlotRequestGate()
    let request = gate.begin()
    let cancellation = gate.cancellation(for: request)

    gate.cancel()

    #expect(cancellation?.isCancelled == true)
    #expect(!gate.accepts(request))
    #expect(gate.cancellation(for: request) == nil)

    let nextRequest = gate.begin()
    #expect(gate.accepts(nextRequest))
    #expect(gate.cancellation(for: nextRequest)?.isCancelled == false)
}

@Test func structuredFormulaGetsAParseableTextProjectionForAccessibility() throws {
    let formula = try SpaceSurfaceExpressionParser.parse("x^2 + y^2").formula

    #expect(SpaceFormulaInfixDescription.make(from: formula) == "(x)^(2) + (y)^(2)")
    let projected = try SpaceSurfaceExpressionParser.parse(SpaceFormulaInfixDescription.make(from: formula)!)
    let direct = try SpaceSurfaceExpressionParser.parse(formula)
    #expect(projected.evaluate(xValue: 2, yValue: 3) == .value(13))
    #expect(direct.evaluate(xValue: 2, yValue: 3) == .value(13))
}

@Test func formulaTextProjectionStabilizesAfterParsing() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("sin(x) + cos(y)")
    let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
    let reparsed = try SpaceSurfaceExpressionParser.parse(projection)

    #expect(SpaceFormulaInfixDescription.make(from: reparsed.formula) == projection)
}

@Test func baseLogarithmKeyboardFormulaProjectsAndRoundTripsItsBase() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("log(2, cos(x) + 2)")
    let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
    let reparsed = try SpaceSurfaceExpressionParser.parse(projection)

    #expect(projection == "log(2, cos(x) + 2)")
    #expect(SpaceFormulaInfixDescription.make(from: reparsed.formula) == projection)
    #expect(reparsed.evaluate(xValue: 0, yValue: 0) == parsed.evaluate(xValue: 0, yValue: 0))
}

@Test func floorAndCeilingKeyboardFormulasHaveParseableSpaceProjection() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("floor(x) + ceil(y)")
    let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
    #expect(projection == "floor(x) + ceil(y)")
    #expect(try SpaceSurfaceExpressionParser.parse(projection).evaluate(xValue: -0.5, yValue: 0.5) == .value(0))
}

@Test func signKeyboardFormulaHasParseableSpaceProjection() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("sgn(x)")
    let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
    #expect(projection == "sgn(x)")
    #expect(try SpaceSurfaceExpressionParser.parse(projection).evaluate(xValue: -1, yValue: 0) == .value(-1))
}

@Test func minimumAndMaximumKeyboardFormulasHaveParseableSpaceProjection() throws {
    for source in ["min(x, y)", "max(x + 1, y)"] {
        let parsed = try SpaceSurfaceExpressionParser.parse(source)
        let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
        #expect(try SpaceSurfaceExpressionParser.parse(projection).evaluate(xValue: -2, yValue: 3)
            == parsed.evaluate(xValue: -2, yValue: 3))
    }
}

@Test func arctangentKeyboardFormulaHasParseableSpaceProjection() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("arctan(x)")
    let projection = try #require(SpaceFormulaInfixDescription.make(from: parsed.formula))
    #expect(projection == "arctan(x)")
    #expect(try SpaceSurfaceExpressionParser.parse(projection).evaluate(xValue: 1, yValue: 0) == .value(Double.pi / 4))
}

@Test func structuredFormulaProjectionPreservesNestedOperations() throws {
    for source in ["(x + 1) / (y - 1)", "sqrt(x^2 + y^2)", "sin((x + y)^2)", "x^(y + 1)"] {
        let original = try SpaceSurfaceExpressionParser.parse(source)
        let projection = try #require(SpaceFormulaInfixDescription.make(from: original.formula))
        let roundTripped = try SpaceSurfaceExpressionParser.parse(projection)

        #expect(roundTripped.evaluate(xValue: 2, yValue: 3) == original.evaluate(xValue: 2, yValue: 3))
        #expect(SpaceFormulaInfixDescription.make(from: roundTripped.formula) == projection)
    }
}

@MainActor
@Test func spatialPointStoreSavesAndReopensAnActiveSpaceDocument() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let source = SpaceSpatialPointStore()
    let point = try source.addPoint(x: "1.25", y: "-2", z: "3.5")
    #expect(source.hasUnsavedChanges)
    try await source.save(to: url)
    #expect(!source.hasUnsavedChanges)

    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    #expect(reopened.points == [point])
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
    _ = try reopened.addPoint(x: "4", y: "5", z: "6")
    try reopened.undo()
    #expect(reopened.points == [point])
    #expect(reopened.hasUnsavedChanges)
}

@MainActor
@Test func mismatchedPublicationDestinationDoesNotChangeDocumentState() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let publishedURL = directory.appendingPathComponent("published.emathica")
    let claimedURL = directory.appendingPathComponent("claimed.emathica")
    let publisher = DurableFilePublisher()
    let publishedDestination = SpaceDocumentDestination(
        url: publishedURL,
        identity: DurableFilePublisher.destinationIdentity(for: publishedURL),
        lease: SavePublicationTestLease()
    )
    let claimedDestination = SpaceDocumentDestination(
        url: claimedURL,
        identity: DurableFilePublisher.destinationIdentity(for: claimedURL),
        lease: SavePublicationTestLease()
    )

    let store = SpaceSpatialPointStore()
    _ = try store.addPoint(x: "1", y: "2", z: "3")
    let request = try store.makeSaveRequest(to: publishedDestination)
    let receipt = try publisher.publish(
        request.metadata,
        archiveSnapshot: request.snapshot,
        expecting: request.expectedStoredSnapshot,
        to: publishedURL
    )

    #expect(throws: SpaceDocumentHostError.publicationDestinationMismatch) {
        try store.acknowledgeSave(
            request,
            publication: SpaceDocumentPublication(destination: claimedDestination, receipt: receipt)
        )
    }
    #expect(store.activeDestination == nil)
    #expect(store.documentURL == nil)
    #expect(store.hasUnsavedChanges)
}

@MainActor
@Test func editsMadeAfterSaveCaptureRemainDirtyAndCanBeSavedAgain() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")
    let publisher = DurableFilePublisher()
    let destination = SpaceDocumentDestination(
        url: url,
        identity: DurableFilePublisher.destinationIdentity(for: url),
        lease: SavePublicationTestLease()
    )
    let store = SpaceSpatialPointStore()
    let firstPoint = try store.addPoint(x: "1", y: "2", z: "3")

    let firstRequest = try store.makeSaveRequest(to: destination)
    let secondPoint = try store.addPoint(x: "4", y: "5", z: "6")
    let firstReceipt = try publisher.publish(
        firstRequest.metadata,
        archiveSnapshot: firstRequest.snapshot,
        expecting: firstRequest.expectedStoredSnapshot,
        to: url
    )
    try store.acknowledgeSave(
        firstRequest,
        publication: SpaceDocumentPublication(destination: destination, receipt: firstReceipt)
    )

    #expect(store.points == [firstPoint, secondPoint])
    #expect(store.hasUnsavedChanges)
    #expect(store.activeDestination?.identity == destination.identity)
    #expect(try publisher.reopen(url).revision == firstRequest.snapshot.revision)

    let secondRequest = try store.makeSaveRequest(to: destination)
    #expect(secondRequest.expectedStoredSnapshot == firstRequest.snapshot)
    let secondReceipt = try publisher.publish(
        secondRequest.metadata,
        archiveSnapshot: secondRequest.snapshot,
        expecting: secondRequest.expectedStoredSnapshot,
        to: url
    )
    try store.acknowledgeSave(
        secondRequest,
        publication: SpaceDocumentPublication(destination: destination, receipt: secondReceipt)
    )

    #expect(!store.hasUnsavedChanges)
    #expect(try publisher.reopen(url).revision == secondRequest.snapshot.revision)
}

@MainActor
@Test func unknownDocumentPartitionsSurviveSpaceOpenAndSave() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let source = SpaceSpatialPointStore()
    let initialURL = directory.appendingPathComponent("initial.emathica")
    let initialDestination = SpaceDocumentDestination(
        url: initialURL,
        identity: DurableFilePublisher.destinationIdentity(for: initialURL),
        lease: SavePublicationTestLease()
    )
    let initial = try source.makeSaveRequest(to: initialDestination).snapshot
    let opaque = DocumentPartitionPayload(
        identifier: "future.feature.payload",
        contentType: "org.emathica.future-feature",
        version: 7,
        bytes: [0, 1, 127, 255]
    )
    let archive = DocumentSnapshot(
        documentID: initial.documentID,
        revision: initial.revision,
        content: initial.content + [opaque]
    )
    let store = SpaceSpatialPointStore()
    try store.installOpenedDocument(SpaceOpenedDocument(snapshot: archive, destination: initialDestination))

    let outputURL = directory.appendingPathComponent("round-trip.emathica")
    let outputDestination = SpaceDocumentDestination(
        url: outputURL,
        identity: DurableFilePublisher.destinationIdentity(for: outputURL),
        lease: SavePublicationTestLease()
    )
    let saveRequest = try store.makeSaveRequest(to: outputDestination)
    let saved = saveRequest.snapshot
    #expect(saved.content.first(where: { $0.identifier == opaque.identifier }) == opaque)

    let publisher = DurableFilePublisher()
    _ = try publisher.publish(
        saveRequest.metadata,
        archiveSnapshot: saved,
        expecting: nil,
        to: outputURL
    )
    let reopened = try publisher.reopen(outputURL)
    let reopenedOpaque = try #require(reopened.content.first(where: { $0.identifier == opaque.identifier }))
    #expect(reopenedOpaque.contentType == opaque.contentType)
    #expect(reopenedOpaque.version == opaque.version)
    #expect(reopenedOpaque.bytes == opaque.bytes)
}

@MainActor
@Test func openedDocumentLeaseReleasesRejectedCandidatesAndReplacedDestinations() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = SpaceSpatialPointStore()
    _ = try source.addPoint(x: "1", y: "2", z: "3")
    let identityA = DurableFilePublisher.destinationIdentity(for: directory.appendingPathComponent("first.emathica"))
    var leaseADestination: SavePublicationTestLease? = SavePublicationTestLease()
    weak var weakLeaseA = leaseADestination
    var destinationA: SpaceDocumentDestination? = SpaceDocumentDestination(
        url: directory.appendingPathComponent("first.emathica"),
        identity: DurableFilePublisher.destinationIdentity(for: directory.appendingPathComponent("first.emathica")),
        lease: leaseADestination!
    )
    let snapshot = try source.makeSaveRequest(to: destinationA!).snapshot
    var openedA: SpaceOpenedDocument? = SpaceOpenedDocument(snapshot: snapshot, destination: destinationA!)
    let store = SpaceSpatialPointStore()
    try store.installOpenedDocument(openedA!)
    openedA = nil
    destinationA = nil
    leaseADestination = nil
    #expect(weakLeaseA != nil)

    let incomplete = DocumentSnapshot(
        documentID: snapshot.documentID,
        revision: snapshot.revision,
        content: snapshot.content.filter { $0.identifier != "space.camera-configurations" }
    )
    var leaseBDestination: SavePublicationTestLease? = SavePublicationTestLease()
    weak var weakLeaseB = leaseBDestination
    let urlB = directory.appendingPathComponent("rejected.emathica")
    var destinationB: SpaceDocumentDestination? = SpaceDocumentDestination(
        url: urlB,
        identity: DurableFilePublisher.destinationIdentity(for: urlB),
        lease: leaseBDestination!
    )
    var openedB: SpaceOpenedDocument? = SpaceOpenedDocument(snapshot: incomplete, destination: destinationB!)
    do {
        try store.installOpenedDocument(openedB!)
        Issue.record("Expected the incomplete candidate to be rejected")
    } catch SpaceSpatialPointStoreError.incompleteSpaceDocument {
        #expect(store.points.count == 1)
        #expect(store.documentURL?.lastPathComponent == "first.emathica")
    }
    openedB = nil
    destinationB = nil
    leaseBDestination = nil
    #expect(weakLeaseB == nil)
    #expect(weakLeaseA != nil)
    #expect(store.activeDestination?.identity == identityA)
    #expect(!store.hasUnsavedChanges)

    var leaseCDestination: SavePublicationTestLease? = SavePublicationTestLease()
    weak var weakLeaseC = leaseCDestination
    let urlC = directory.appendingPathComponent("replacement.emathica")
    var destinationC: SpaceDocumentDestination? = SpaceDocumentDestination(
        url: urlC,
        identity: DurableFilePublisher.destinationIdentity(for: urlC),
        lease: leaseCDestination!
    )
    var openedC: SpaceOpenedDocument? = SpaceOpenedDocument(snapshot: snapshot, destination: destinationC!)
    try store.installOpenedDocument(openedC!)
    openedC = nil
    destinationC = nil
    leaseCDestination = nil

    #expect(store.documentURL?.lastPathComponent == "replacement.emathica")
    #expect(weakLeaseA == nil)
    #expect(weakLeaseC != nil)
    weakLeaseA = nil
    weakLeaseB = nil
    weakLeaseC = nil
}

@MainActor
@Test func spatialPointCoordinateEditPreservesObjectAndSupportsUndoRedoAndReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1/2", y: "-2", z: "7/3")
    try store.updatePoint(point.id, x: "-5/4", y: "6/3", z: "11")
    let edited = try #require(store.points.first)
    #expect(edited.id == point.id)
    #expect(edited.label == point.label)
    #expect(edited.definition.x == (try ExactNumber(numerator: -5, denominator: 4)))
    #expect(edited.definition.y == (try ExactNumber(numerator: 2)))
    #expect(edited.definition.z == (try ExactNumber(numerator: 11)))

    try store.undo()
    #expect(store.points == [point])
    try store.redo()
    #expect(store.points.first?.id == point.id)
    #expect(store.points.first?.definition.x == (try ExactNumber(numerator: -5, denominator: 4)))

    try await store.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    #expect(reopened.points.first?.id == point.id)
    #expect(reopened.points.first?.label == point.label)
    #expect(reopened.points.first?.definition.z == (try ExactNumber(numerator: 11)))
}

@MainActor
@Test func constrainedSpatialPointMovePreservesFixedCoordinateAndUsesDocumentHistory() throws {
    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1/2", y: "-2", z: "7/3")

    let snap = try store.movePoint(
        point.id,
        to: SpatialPoint3D(x: 3.1250004, y: 9, z: -4.5)!,
        on: .xy
    )
    let moved = try #require(store.points.first)
    #expect(moved.id == point.id)
    #expect(moved.definition.x == (try ExactNumber(numerator: 3_125_000, denominator: 1_000_000)))
    #expect(moved.definition.y == (try ExactNumber(numerator: 9)))
    #expect(moved.definition.z == point.definition.z)
    #expect(snap.maximumCoordinateSnapError <= SpatialPointMoveQuantization.maximumSnapError)

    try store.undo()
    #expect(store.points == [point])
    try store.redo()
    #expect(store.points.first == moved)
}

@MainActor
@Test func spatialPointMoveCommitsAgainstItsCurrentDocumentRevision() throws {
    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1", y: "2", z: "3")

    let accepted = store.commitSpatialPointMove(
        id: point.id,
        candidate: SpatialPoint3D(x: 8, y: 9, z: 10)!,
        arithmeticErrorRadius: SpatialPoint3DErrorRadius(x: 0, y: 0, z: 0),
        constraint: .xy,
        basedOn: store.documentRevision
    )

    #expect(accepted)
    #expect(store.points.first?.definition.x == (try ExactNumber(numerator: 8)))
    #expect(store.points.first?.definition.y == (try ExactNumber(numerator: 9)))
    #expect(store.points.first?.definition.z == point.definition.z)
    #expect(!store.pointMoveStatusIsError)
}

@MainActor
@Test func spatialPointMoveRejectsCandidateFromAnOlderDocumentRevision() throws {
    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1", y: "2", z: "3")
    let dragRevision = store.documentRevision

    try store.updatePoint(point.id, x: "1", y: "2", z: "4")
    let newerPoints = store.points

    let accepted = store.commitSpatialPointMove(
        id: point.id,
        candidate: SpatialPoint3D(x: 8, y: 9, z: 10)!,
        arithmeticErrorRadius: nil,
        constraint: .xy,
        basedOn: dragRevision
    )

    #expect(!accepted)
    #expect(store.points == newerPoints)
    #expect(store.points.first?.definition.z == (try ExactNumber(numerator: 4)))
    #expect(store.pointMoveStatusIsError)
    #expect(store.pointMoveStatus.contains("document changed during the drag"))
}

@MainActor
@Test func spatialPointMoveDoesNotCommitWithoutAUsableArithmeticBound() throws {
    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1", y: "2", z: "3")
    let originalPoints = store.points

    let accepted = store.commitSpatialPointMove(
        id: point.id,
        candidate: SpatialPoint3D(x: 8, y: 9, z: 10)!,
        arithmeticErrorRadius: nil,
        constraint: .xy,
        basedOn: store.documentRevision
    )

    #expect(!accepted)
    #expect(store.points == originalPoints)
    #expect(store.pointMoveStatusIsError)
    #expect(store.pointMoveStatus.contains("arithmetic error is unknown"))
}

@MainActor
@Test func staleSpaceDocumentSavePreservesEditsAndCanSaveAs() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let sharedURL = directory.appendingPathComponent("shared.emathica")
    let saveAsURL = directory.appendingPathComponent("recovered-copy.emathica")

    let original = SpaceSpatialPointStore()
    let baselinePoint = try original.addPoint(x: "0", y: "0", z: "0")
    try await original.save(to: sharedURL)

    let winningSession = SpaceSpatialPointStore()
    let staleSession = SpaceSpatialPointStore()
    try await winningSession.open(from: sharedURL)
    try await staleSession.open(from: sharedURL)
    _ = try winningSession.addPoint(x: "1", y: "2", z: "3")
    _ = try staleSession.addPoint(x: "4", y: "5", z: "6")

    try await winningSession.save(to: sharedURL)
    var conflictDescription: String?
    do {
        try await staleSession.save(to: sharedURL)
    } catch let error as DurableFilePublisherError {
        conflictDescription = error.localizedDescription
    }
    #expect(conflictDescription?.contains("Save As") == true)
    #expect(staleSession.hasUnsavedChanges)
    #expect(staleSession.points.count == 2)
    #expect(staleSession.points.first == baselinePoint)

    let winnerOnDisk = SpaceSpatialPointStore()
    try await winnerOnDisk.open(from: sharedURL)
    #expect(Set(winnerOnDisk.points.map(\.id)) == Set(winningSession.points.map(\.id)))
    #expect(winnerOnDisk.points.count == 2)

    try await staleSession.save(to: saveAsURL)
    #expect(!staleSession.hasUnsavedChanges)
    let recoveredCopy = SpaceSpatialPointStore()
    try await recoveredCopy.open(from: saveAsURL)
    #expect(Set(recoveredCopy.points.map(\.id)) == Set(staleSession.points.map(\.id)))
    #expect(recoveredCopy.points.count == 2)
}

@MainActor
@Test func implicitSurfaceDefinitionsShareDocumentHistoryAndSurviveFileReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let formula = try SpaceImplicitSurfaceExpressionParser.parse("sin(x) + y^2 + z").formula
    let domain = try SpaceImplicitSurfaceDomain(x: -2...2, y: -3...3, z: -4...4)
    let id = UUID()
    let layer = try SpaceImplicitSurfaceLayerDefinition(
        id: id, formula: formula, domain: domain, subdivisions: 20, paletteIndex: 2, isVisible: false
    )
    let document = try SpaceImplicitSurfaceDocument(layers: [layer], selectedLayerID: id)
    let source = SpaceSpatialPointStore()
    try source.replaceImplicitSurfaceDocument(document)
    _ = try source.addPoint(x: "0.5", y: "-2", z: "3")
    try source.undo()
    #expect(source.points.isEmpty)
    #expect(source.implicitSurfaceDocument == document)

    let recoloredLayer = try SpaceImplicitSurfaceLayerDefinition(
        id: id, formula: formula, domain: domain, subdivisions: 20, paletteIndex: 4, isVisible: false
    )
    let recoloredDocument = try SpaceImplicitSurfaceDocument(layers: [recoloredLayer], selectedLayerID: id)
    try source.replaceImplicitSurfaceDocument(recoloredDocument)
    try source.undo()
    #expect(source.implicitSurfaceDocument == document)
    try source.redo()
    #expect(source.implicitSurfaceDocument == recoloredDocument)

    try await source.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)

    #expect(reopened.points.isEmpty)
    #expect(reopened.implicitSurfaceDocument == recoloredDocument)
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
}

@MainActor
@Test func parametricCurveDefinitionSharesDocumentHistoryAndSurvivesFileReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "cos(t)", y: "sin(t)", z: "t / 4")
    let document = try SpaceParametricCurveDocument(
        id: UUID(), xFormula: curve.xFormula, yFormula: curve.yFormula, zFormula: curve.zFormula,
        parameterLowerFormula: SpaceFormulaRealParser.parseFormula("-pi"),
        parameterUpperFormula: SpaceFormulaRealParser.parseFormula("pi"), subdivisions: 600
    )
    let source = SpaceSpatialPointStore()
    try source.replaceParametricCurveDocument(document)
    _ = try source.addPoint(x: "0.5", y: "-2", z: "3")
    try source.undo()
    #expect(source.points.isEmpty)
    #expect(source.parametricCurveDocument == document)

    try await source.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)

    #expect(reopened.parametricCurveDocument == document)
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
    let archive = try DurableFilePublisher().reopen(url)
    let curvePayload = try #require(archive.content.first(where: { $0.identifier == "space.parametric-curve-definition" }))
    #expect(curvePayload.bytes.count < SnapshotArchive.maximumPayloadBytes)
}

@MainActor
@Test func parametricSurfaceDefinitionSharesDocumentHistoryAndSurvivesFileReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        x: "cos(u) * cos(v)", y: "sin(u) * cos(v)", z: "sin(v)"
    )
    let document = try SpaceParametricSurfaceDocument(
        id: UUID(), xFormula: surface.xFormula, yFormula: surface.yFormula, zFormula: surface.zFormula,
        uLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
        uUpperFormula: SpaceFormulaRealParser.parseFormula("2*pi"),
        vLowerFormula: SpaceFormulaRealParser.parseFormula("-pi/2"),
        vUpperFormula: SpaceFormulaRealParser.parseFormula("pi/2"), subdivisions: 60
    )
    let source = SpaceSpatialPointStore()
    try source.replaceParametricSurfaceDocument(document)
    _ = try source.addPoint(x: "0.5", y: "-2", z: "3")
    try source.undo()
    #expect(source.points.isEmpty)
    #expect(source.parametricSurfaceDocument == document)

    try await source.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)

    #expect(reopened.parametricSurfaceDocument == document)
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
}

@MainActor
@Test func explicitBaseLogarithmParametricSurfaceFormulaSurvivesDocumentReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let xFormula = try SpaceSurfaceExpressionParser.parse("1").formula
    let yFormula = try SpaceSurfaceExpressionParser.parse("2").formula
    let zFormula = try SpaceSurfaceExpressionParser.parse("log(2, 8)").formula
    let document = try SpaceParametricSurfaceDocument(
        id: UUID(), xFormula: xFormula, yFormula: yFormula, zFormula: zFormula,
        uLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
        uUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
        vLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
        vUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
        subdivisions: 2
    )
    let source = SpaceSpatialPointStore()
    try source.replaceParametricSurfaceDocument(document)
    try await source.save(to: url)

    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    let restored = try #require(reopened.parametricSurfaceDocument)
    #expect(restored.zFormula.content == zFormula.content)
    let definition = try SpaceParametricSurfaceExpressionParser.parse(
        xFormula: restored.xFormula,
        yFormula: restored.yFormula,
        zFormula: restored.zFormula
    )
    #expect(definition.evaluate(uValue: 0.5, vValue: 0.5) == .point(
        SpacePoint3D(x: 1, y: 2, z: 3)
    ))
    #expect(!reopened.hasUnsavedChanges)
}

@MainActor
@Test func explicitSurfaceDefinitionSharesDocumentHistoryAndSurvivesFileReopen() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let formula = try SpaceSurfaceExpressionParser.parse("x^2 + y^2").formula
    let document = try SpaceExplicitSurfaceDocument(
        id: UUID(), formula: formula,
        xLowerFormula: SpaceFormulaRealParser.parseFormula("-pi"),
        xUpperFormula: SpaceFormulaRealParser.parseFormula("pi"),
        yLowerFormula: SpaceFormulaRealParser.parseFormula("-2"),
        yUpperFormula: SpaceFormulaRealParser.parseFormula("2"), subdivisions: 40
    )
    let source = SpaceSpatialPointStore()
    try source.replaceExplicitSurfaceDocument(document)
    _ = try source.addPoint(x: "0.5", y: "-2", z: "3")
    try source.undo()
    #expect(source.points.isEmpty)
    #expect(source.explicitSurfaceDocument == document)

    try await source.save(to: url)
    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)

    #expect(reopened.explicitSurfaceDocument == document)
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
}

@MainActor
@Test func allSpaceAuthorDefinitionsCoexistAcrossOneFileRoundTrip() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let implicitFormula = try SpaceImplicitSurfaceExpressionParser.parse("x + y + z").formula
    let implicitDomain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -2...2, z: -3...3)
    let implicitID = UUID()
    let implicitLayer = try SpaceImplicitSurfaceLayerDefinition(
        id: implicitID, formula: implicitFormula, domain: implicitDomain,
        subdivisions: 12, paletteIndex: 2, isVisible: true
    )
    let implicitDocument = try SpaceImplicitSurfaceDocument(layers: [implicitLayer], selectedLayerID: implicitID)

    let curveExpression = try SpaceParametricCurveExpressionParser.parse(
        x: "cos(t)", y: "sin(t)", z: "t"
    )
    let curveDocument = try SpaceParametricCurveDocument(
        xFormula: curveExpression.xFormula, yFormula: curveExpression.yFormula, zFormula: curveExpression.zFormula,
        parameterLowerFormula: SpaceFormulaRealParser.parseFormula("-pi"),
        parameterUpperFormula: SpaceFormulaRealParser.parseFormula("pi"), subdivisions: 80
    )

    let parametricSurface = try SpaceParametricSurfaceExpressionParser.parse(
        x: "u", y: "v", z: "u * v"
    )
    let parametricSurfaceDocument = try SpaceParametricSurfaceDocument(
        xFormula: parametricSurface.xFormula, yFormula: parametricSurface.yFormula, zFormula: parametricSurface.zFormula,
        uLowerFormula: SpaceFormulaRealParser.parseFormula("-2"),
        uUpperFormula: SpaceFormulaRealParser.parseFormula("2"),
        vLowerFormula: SpaceFormulaRealParser.parseFormula("-3"),
        vUpperFormula: SpaceFormulaRealParser.parseFormula("3"), subdivisions: 24
    )

    let explicitFormula = try SpaceSurfaceExpressionParser.parse("x^2 + y^2").formula
    let explicitSurfaceDocument = try SpaceExplicitSurfaceDocument(
        formula: explicitFormula,
        xLowerFormula: SpaceFormulaRealParser.parseFormula("-4"),
        xUpperFormula: SpaceFormulaRealParser.parseFormula("4"),
        yLowerFormula: SpaceFormulaRealParser.parseFormula("-5"),
        yUpperFormula: SpaceFormulaRealParser.parseFormula("5"), subdivisions: 40
    )

    let source = SpaceSpatialPointStore()
    try source.replaceImplicitSurfaceDocument(implicitDocument)
    try source.replaceParametricCurveDocument(curveDocument)
    try source.replaceParametricSurfaceDocument(parametricSurfaceDocument)
    try source.replaceExplicitSurfaceDocument(explicitSurfaceDocument)
    let explicitCamera = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 12, y: 8, z: 4), target: CanvasPoint3D(x: 2, y: 1, z: -1),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 42
    )
    let curveCamera = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: -4, y: 6, z: 10), target: CanvasPoint3D(x: 0, y: 1, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 55
    )
    let comparisonCamera = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 0, y: 12, z: 3), target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 48
    )
    let point = try source.addPoint(x: "0.5", y: "-2", z: "3")
    try source.setCameraConfiguration(explicitCamera, for: .explicitSurface)
    try source.setCameraConfiguration(comparisonCamera, for: .explicitSurfaceComparison)
    try source.setCameraConfiguration(curveCamera, for: .parametricCurve)
    try await source.save(to: url)

    let archive = try DurableFilePublisher().reopen(url)
    #expect(archive.content.contains { $0.identifier == "space.implicit-surface-layers" })
    #expect(archive.content.contains { $0.identifier == "space.parametric-curve-definition" })
    #expect(archive.content.contains { $0.identifier == "space.parametric-surface-definition" })
    #expect(archive.content.contains { $0.identifier == "space.explicit-surface-definition" })
    #expect(archive.content.contains {
        $0.identifier == "space.camera-configurations" && $0.version == 2
    })
    #expect(archive.content.contains {
        $0.identifier == "space.document.manifest" && $0.version == 2
    })

    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    #expect(reopened.points == [point])
    #expect(reopened.implicitSurfaceDocument == implicitDocument)
    #expect(reopened.parametricCurveDocument == curveDocument)
    #expect(reopened.parametricSurfaceDocument == parametricSurfaceDocument)
    #expect(reopened.explicitSurfaceDocument == explicitSurfaceDocument)
    #expect(reopened.cameraConfiguration(for: .explicitSurface) == explicitCamera)
    #expect(reopened.cameraConfiguration(for: .explicitSurfaceComparison) == comparisonCamera)
    #expect(reopened.cameraConfiguration(for: .parametricCurve) == curveCamera)
    #expect(reopened.cameraConfiguration(for: .implicitSurface) == nil)
    #expect(!reopened.hasUnsavedChanges)
    #expect(!reopened.canUndo)
}


@MainActor
@Test func repeatingSameCameraConfigurationDoesNotCreateAnotherHistoryRevision() throws {
    let store = SpaceSpatialPointStore()
    let configuration = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 8, y: 6, z: 4), target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 50
    )
    try store.setCameraConfiguration(configuration, for: .explicitSurface)
    try store.setCameraConfiguration(configuration, for: .explicitSurface)

    try store.undo()
    #expect(store.cameraConfiguration(for: .explicitSurface) == nil)
    #expect(!store.canUndo)
}

@MainActor
@Test func spatialPointMutationInvalidatesCameraBoundsInOneUndoableRevision() throws {
    let store = SpaceSpatialPointStore()
    let explicitCamera = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 12, y: 8, z: 4), target: CanvasPoint3D(x: 2, y: 1, z: -1),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 42
    )
    let curveCamera = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: -4, y: 6, z: 10), target: CanvasPoint3D(x: 0, y: 1, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 55
    )
    try store.setCameraConfiguration(explicitCamera, for: .explicitSurface)
    try store.setCameraConfiguration(curveCamera, for: .parametricCurve)

    let point = try store.addPoint(x: "20", y: "20", z: "20")
    #expect(store.points == [point])
    #expect(store.cameraConfiguration(for: .explicitSurface) == nil)
    #expect(store.cameraConfiguration(for: .parametricCurve) == nil)
    #expect(store.canUndo)

    try store.undo()
    #expect(store.points.isEmpty)
    #expect(store.cameraConfiguration(for: .explicitSurface) == explicitCamera)
    #expect(store.cameraConfiguration(for: .parametricCurve) == curveCamera)

    try store.redo()
    #expect(store.points == [point])
    #expect(store.cameraConfiguration(for: .explicitSurface) == nil)
    #expect(store.cameraConfiguration(for: .parametricCurve) == nil)
}

@MainActor
@Test func versionOneSpaceArchiveOpensWithEmptyCameraConfigurations() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("legacy-space.emathica")

    let source = SpaceSpatialPointStore()
    let formula = try SpaceImplicitSurfaceExpressionParser.parse("x + y + z").formula
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let layer = try SpaceImplicitSurfaceLayerDefinition(
        id: UUID(), formula: formula, domain: domain, subdivisions: 8, paletteIndex: 0, isVisible: true
    )
    let implicit = try SpaceImplicitSurfaceDocument(layers: [layer], selectedLayerID: layer.id)
    try source.replaceImplicitSurfaceDocument(implicit)
    try await source.save(to: url)

    let publisher = DurableFilePublisher()
    let archive = try publisher.reopen(url)
    let legacyContent = archive.content.compactMap { payload -> PartitionPayload? in
        if payload.identifier == "space.camera-configurations" { return nil }
        guard payload.identifier == "space.document.manifest" else { return payload }
        return PartitionPayload(
            identifier: payload.identifier, contentType: payload.contentType, version: 1,
            bytes: Array("space-document-v1:implicit-surface-layers-required".utf8)
        )
    }
    let legacySnapshot = DocumentSnapshot(
        documentID: archive.documentID, revision: archive.revision, content: legacyContent
    )
    try Data(SnapshotArchive.encode(legacySnapshot)).write(to: url, options: .atomic)

    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    #expect(reopened.implicitSurfaceDocument == implicit)
    #expect(reopened.cameraConfiguration(for: .explicitSurface) == nil)
    #expect(!reopened.hasUnsavedChanges)
}

@MainActor
@Test func versionOneCameraConfigurationPartitionRemainsReadable() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("legacy-camera-space.emathica")

    let configuration = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 8, y: 6, z: 4), target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0), verticalFieldOfViewDegrees: 50
    )
    let source = SpaceSpatialPointStore()
    try source.setCameraConfiguration(configuration, for: .explicitSurface)
    try await source.save(to: url)

    let archive = try DurableFilePublisher().reopen(url)
    let legacyCameraContent = archive.content.map { payload in
        guard payload.identifier == "space.camera-configurations" else { return payload }
        return PartitionPayload(
            identifier: payload.identifier, contentType: payload.contentType, version: 1, bytes: payload.bytes
        )
    }
    let legacySnapshot = DocumentSnapshot(
        documentID: archive.documentID, revision: archive.revision, content: legacyCameraContent
    )
    try Data(SnapshotArchive.encode(legacySnapshot)).write(to: url, options: .atomic)

    let reopened = SpaceSpatialPointStore()
    try await reopened.open(from: url)
    #expect(reopened.cameraConfiguration(for: .explicitSurface) == configuration)
    #expect(reopened.cameraConfiguration(for: .explicitSurfaceComparison) == nil)
}

@MainActor
@Test func missingCameraPartitionFailsWithoutReplacingLiveDocument() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("incomplete-space.emathica")

    let source = SpaceSpatialPointStore()
    try await source.save(to: url)
    let archive = try DurableFilePublisher().reopen(url)
    let incomplete = DocumentSnapshot(
        documentID: archive.documentID, revision: archive.revision,
        content: archive.content.filter { $0.identifier != "space.camera-configurations" }
    )
    try Data(SnapshotArchive.encode(incomplete)).write(to: url, options: .atomic)

    let target = SpaceSpatialPointStore()
    let before = try target.addPoint(x: "4", y: "5", z: "6")
    do {
        try await target.open(from: url)
        Issue.record("Expected the missing camera partition to be rejected")
    } catch SpaceSpatialPointStoreError.incompleteSpaceDocument {
        #expect(target.points == [before])
    }
}

@MainActor
@Test func missingRequiredSpacePartitionFailsWithoutReplacingLiveDocument() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("space.emathica")

    let source = SpaceSpatialPointStore()
    let formula = try SpaceImplicitSurfaceExpressionParser.parse("x + y + z").formula
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let layer = try SpaceImplicitSurfaceLayerDefinition(
        id: UUID(), formula: formula, domain: domain, subdivisions: 8, paletteIndex: 0, isVisible: true
    )
    let document = try SpaceImplicitSurfaceDocument(layers: [layer], selectedLayerID: layer.id)
    try source.replaceImplicitSurfaceDocument(document)
    try await source.save(to: url)

    let publisher = DurableFilePublisher()
    let archive = try publisher.reopen(url)
    let incomplete = DocumentSnapshot(
        documentID: archive.documentID,
        revision: archive.revision,
        content: archive.content.filter { $0.identifier != "space.implicit-surface-layers" }
    )
    try Data(SnapshotArchive.encode(incomplete)).write(to: url, options: .atomic)

    let target = SpaceSpatialPointStore()
    let before = try target.addPoint(x: "4", y: "5", z: "6")
    do {
        try await target.open(from: url)
        Issue.record("Expected the incomplete Space document to be rejected")
    } catch SpaceSpatialPointStoreError.incompleteSpaceDocument {
        #expect(target.points == [before])
    }
}

@MainActor
@Test func canvasCameraConfigurationMapsToAndFromSpaceSceneKitRig() throws {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    let configuration = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 12, y: 8, z: 4),
        target: CanvasPoint3D(x: 2, y: 1, z: -1),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 42
    )

    #expect(SpaceSceneCameraController.apply(configuration, cameraNode: camera, target: target))
    #expect(camera.position.x == 12)
    #expect(camera.position.y == 8)
    #expect(camera.position.z == 4)
    #expect(target.position.x == 2)
    #expect(target.position.y == 1)
    #expect(target.position.z == -1)
    #expect(camera.camera?.fieldOfView == 42)
    #expect(SpaceSceneCameraController.configuration(cameraNode: camera, target: target) == configuration)
}

@MainActor
@Test func restoringOutOfRangeCameraPoseClampsOnceWithoutReapplyingOldPose() throws {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    let savedPose = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 0, y: 10, z: 0.1),
        target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 50
    )
    let supportedPose = try #require(SpaceSceneCameraController.supportedOrbitConfiguration(savedPose))

    #expect(supportedPose != savedPose)
    let restoredDistance = hypot(
        hypot(supportedPose.position.x - supportedPose.target.x,
              supportedPose.position.z - supportedPose.target.z),
        supportedPose.position.y - supportedPose.target.y
    )
    #expect(abs(restoredDistance - hypot(10, 0.1)) < 1e-12)
    #expect(SpaceSceneCameraController.apply(savedPose, cameraNode: camera, target: target))
    #expect(SpaceSceneCameraController.matches(savedPose, cameraNode: camera, target: target))

    let currentPose = try #require(SpaceSceneCameraController.configuration(cameraNode: camera, target: target))
    let elevation = atan2(
        currentPose.position.y - currentPose.target.y,
        hypot(currentPose.position.x - currentPose.target.x, currentPose.position.z - currentPose.target.z)
    )
    #expect(abs(elevation - SpaceSceneCameraController.maximumOrbitElevation) < 1e-6)

    let below = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 0, y: -10, z: 0.1),
        target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 50
    )
    let boundedBelow = try #require(SpaceSceneCameraController.supportedOrbitConfiguration(below))
    #expect(boundedBelow.position.y < 0)
    #expect(abs(atan2(boundedBelow.position.y, hypot(boundedBelow.position.x, boundedBelow.position.z))
        + SpaceSceneCameraController.maximumOrbitElevation) < 1e-12)
}

@MainActor
@Test func frameSpatialPointsFitsLargeCoordinatesWithoutChangingThem() throws {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    let points = [SCNVector3(100_000, 0, 0), SCNVector3(100_010, 20, -30)]

    #expect(SpaceSceneCameraController.frame(points: points, cameraNode: camera, target: target))
    #expect(abs(target.position.x - 100_005) < 0.01)
    #expect(abs(target.position.y - 10) < 0.01)
    #expect(abs(target.position.z + 15) < 0.01)
    #expect(camera.position.x > 100_005)
    let cameraDistance = hypot(
        hypot(camera.position.x - target.position.x, camera.position.y - target.position.y),
        camera.position.z - target.position.z
    )
    #expect(cameraDistance > 5_000 && cameraDistance < 20_000)
    #expect(camera.camera!.zFar >= 10_000)
    #expect(SpaceSceneCameraController.configuration(cameraNode: camera, target: target) != nil)
    #expect(points[0].x == 100_000 && points[1].x == 100_010)
}

@MainActor
@Test func frameSpatialPointsRejectsEmptyOrUnrepresentablePositionsWithoutChangingCamera() {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(10, 8, 10)
    let originalPosition = camera.position

    #expect(!SpaceSceneCameraController.frame(points: [], cameraNode: camera, target: target))
    #expect(!SpaceSceneCameraController.frame(
        points: [SCNVector3(Float.infinity, 0, 0)], cameraNode: camera, target: target
    ))
    #expect(camera.position.x == originalPosition.x)
    #expect(camera.position.y == originalPosition.y)
    #expect(camera.position.z == originalPosition.z)
    #expect(target.position.x == 0)
    #expect(target.position.y == 0)
    #expect(target.position.z == 0)
}

@MainActor
@Test func sceneOverviewFramesTheWholeSceneWithoutChangingTheMainCamera() {
    let scene = SCNScene()
    let mainCamera = SpaceCameraNode()
    mainCamera.camera = SCNCamera()
    mainCamera.position = SCNVector3(12, 8, 4)
    let mainTarget = SCNNode()
    mainTarget.position = SCNVector3(2, 1, -1)
    let overview = SpaceSceneOverviewController(scene: scene)
    var bounds = SpaceSceneOverviewBounds()
    bounds.include(SCNVector3(-3, -2, -4))
    bounds.include(SCNVector3(3, 8, 4))
    bounds.include(SCNVector3(1_000, 1_000, 1_000))

    overview.update(bounds: bounds, hasSharedPoints: false)
    #expect(!overview.view.isAvailableToShow)
    overview.update(bounds: bounds, hasSharedPoints: true)

    #expect(overview.view.isAvailableToShow)
    #expect(overview.cameraNode !== mainCamera)
    #expect(abs(overview.cameraTarget.position.x - 498.5) < 0.01)
    #expect(abs(overview.cameraTarget.position.y - 499) < 0.01)
    #expect(abs(overview.cameraTarget.position.z - 498) < 0.01)
    #expect(mainCamera.position.x == 12 && mainCamera.position.y == 8 && mainCamera.position.z == 4)
    #expect(mainTarget.position.x == 2 && mainTarget.position.y == 1 && mainTarget.position.z == -1)

    overview.update(bounds: bounds, hasSharedPoints: false)
    #expect(!overview.view.isAvailableToShow)
}

@MainActor
@Test func sceneOverviewStaysAboveTheFloatingFormulaWorkspace() {
    let sceneView = SpaceControlledSceneView(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
    let overview = SpaceSceneOverviewInsetView(scene: SCNScene(), pointOfView: SCNNode())
    overview.isAvailableToShow = true
    sceneView.sceneOverview = overview

    sceneView.layout()

    #expect(overview.frame.minX == 12)
    #expect(overview.frame.maxY == sceneView.bounds.height - 12)
    #expect(overview.frame.width == 180)
    #expect(overview.frame.height == 96)
    #expect(!overview.isHidden)
}

@MainActor
@Test func sceneOverviewVisibilityUsesInclusiveViewportThresholds() {
    let overview = SpaceSceneOverviewInsetView(scene: SCNScene(), pointOfView: SCNNode())
    overview.isAvailableToShow = true
    let sceneView = SpaceControlledSceneView(frame: NSRect(x: 0, y: 0, width: 620, height: 380))
    sceneView.sceneOverview = overview

    sceneView.layout()
    #expect(!overview.isHidden)

    sceneView.setFrameSize(NSSize(width: 619, height: 380))
    sceneView.layout()
    #expect(overview.isHidden)

    sceneView.setFrameSize(NSSize(width: 620, height: 379))
    sceneView.layout()
    #expect(overview.isHidden)
}

@Test func sceneOverviewBoundsIgnoreNonFiniteCoordinatesAndExposeTheFullBox() {
    var bounds = SpaceSceneOverviewBounds()
    bounds.include(SCNVector3(Float.nan, 0, 0))
    #expect(bounds.isEmpty)

    bounds.include(SCNVector3(-2, -3, -4))
    bounds.include(SCNVector3(5, 6, 7))
    let corners = bounds.framingPositions
    #expect(corners.count == 8)
    #expect(corners.contains { $0.x == -2 && $0.y == -3 && $0.z == -4 })
    #expect(corners.contains { $0.x == 5 && $0.y == 6 && $0.z == 7 })
}

@Test func sceneOverviewMeshBoundsAreRecomputedOnlyWhenRenderRevisionOrScaleChanges() {
    var cache = SpaceSceneOverviewMeshBoundsCache()
    let firstIdentity = UUID()
    let secondIdentity = UUID()
    var computations = 0

    func computedBounds(_ x: Float) -> SpaceSceneOverviewBounds {
        computations += 1
        var bounds = SpaceSceneOverviewBounds()
        bounds.include(SCNVector3(CGFloat(x), 0, 0))
        return bounds
    }

    let first = cache.resolve(meshRevisions: [firstIdentity], displayScale: 1) {
        computedBounds(1)
    }
    let repeated = cache.resolve(meshRevisions: [firstIdentity], displayScale: 1) {
        computedBounds(2)
    }
    #expect(first == repeated)
    #expect(computations == 1)

    _ = cache.resolve(meshRevisions: [firstIdentity], displayScale: 0.5) {
        computedBounds(3)
    }
    _ = cache.resolve(meshRevisions: [secondIdentity], displayScale: 0.5) {
        computedBounds(4)
    }
    #expect(computations == 3)
}

@MainActor
@Test func triangleSceneReplacesGeometryWhenSameLayerIsResampled() throws {
    let identity = UUID()
    let first = try SpaceParametricSurfaceSampler().sample(
        SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0"),
        uRange: -1...1,
        vRange: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let second = try SpaceParametricSurfaceSampler().sample(
        SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "u"),
        uRange: -1...1,
        vRange: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let coordinator = TriangleSurfaceSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ mesh: SpaceParametricSurfaceMesh) {
        coordinator.install(
            [mesh],
            meshColorIndices: [identity: 0],
            selectedPoint: nil,
            spatialPoints: [],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            viewportPreview: nil,
            onCameraConfigurationChange: { _ in }
        )
    }

    install(first)
    let firstNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("surface:") == true })
    let firstGeometry = try #require(firstNode.geometry)
    let firstCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    let firstCameraPosition = firstCamera.position

    install(second)
    let updatedNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("surface:") == true })
    let updatedGeometry = try #require(updatedNode.geometry)
    let updatedCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    #expect(first.identity == second.identity)
    #expect(first.renderRevision != second.renderRevision)
    #expect(firstNode === updatedNode)
    #expect(firstGeometry !== updatedGeometry)
    #expect(updatedCamera.position.x == firstCameraPosition.x)
    #expect(updatedCamera.position.y == firstCameraPosition.y)
    #expect(updatedCamera.position.z == firstCameraPosition.z)
}

@MainActor
@Test func triangleSceneRefreshesCachedMeshExtentForNewRevision() throws {
    let identity = UUID()
    let definition = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0")
    let smallMesh = try SpaceParametricSurfaceSampler().sample(
        definition, uRange: -1...1, vRange: -1...1, subdivisions: 2, identity: identity
    )
    let largeMesh = try SpaceParametricSurfaceSampler().sample(
        definition, uRange: -1_000...1_000, vRange: -1_000...1_000,
        subdivisions: 2, identity: identity
    )
    let point = GeometrySpatialPoint(
        id: UUID(), label: "P",
        definition: SpatialFreePointDefinition(
            space: SpatialSpaceReference(UUID()),
            x: try ExactNumber(numerator: 1),
            y: try ExactNumber(numerator: 2),
            z: try ExactNumber(numerator: 3)
        )
    )
    let coordinator = TriangleSurfaceSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ mesh: SpaceParametricSurfaceMesh) {
        coordinator.install(
            [mesh], meshColorIndices: [identity: 0],
            selectedPoint: SpacePoint3D(x: 0, y: 0, z: 0),
            spatialPoints: [point],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            viewportPreview: nil,
            onCameraConfigurationChange: { _ in }
        )
    }

    install(smallMesh)
    let firstMarker = try #require(coordinator.scene.rootNode.childNodes
        .flatMap(\.childNodes).first { $0.name == "spatial point P" })
    let firstMarkerRadius = try #require((firstMarker.geometry as? SCNSphere)?.radius)
    let firstSelectedPoint = try #require(coordinator.scene.rootNode.childNodes
        .first { $0.geometry is SCNSphere })
    let firstSelectedRadius = try #require((firstSelectedPoint.geometry as? SCNSphere)?.radius)

    install(largeMesh)
    let updatedMarker = try #require(coordinator.scene.rootNode.childNodes
        .flatMap(\.childNodes).first { $0.name == "spatial point P" })
    let updatedMarkerRadius = try #require((updatedMarker.geometry as? SCNSphere)?.radius)
    let updatedSelectedPoint = try #require(coordinator.scene.rootNode.childNodes
        .first { $0.geometry is SCNSphere })
    let updatedSelectedRadius = try #require((updatedSelectedPoint.geometry as? SCNSphere)?.radius)

    #expect(smallMesh.identity == largeMesh.identity)
    #expect(smallMesh.renderRevision != largeMesh.renderRevision)
    #expect(updatedMarkerRadius > firstMarkerRadius)
    #expect(updatedSelectedRadius > firstSelectedRadius)
}

@MainActor
@Test func triangleSceneInstallsViewportClippedParametricPreview() throws {
    let mesh = try SpaceParametricSurfaceSampler().sample(
        SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0"),
        uRange: -10...10, vRange: -10...10, subdivisions: 8
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(800, 600), targetSideFraction: 0.8,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportSurfacePreview.make(from: mesh, clippedTo: domain))
    let coordinator = TriangleSurfaceSceneCoordinator()
    coordinator.install(
        [mesh], meshColorIndices: [:], selectedPoint: nil, spatialPoints: [],
        resetRequest: UUID(), framePlotRequest: UUID(), cameraCommand: nil,
        showsReferenceGeometry: false, cameraConfiguration: nil, viewportPreview: preview,
        onCameraConfigurationChange: { _ in }
    )

    let node = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("surface:") == true })
    let geometry = try #require(node.geometry)
    let vertices = try #require(geometry.sources(for: .vertex).first)
    let triangles = try #require(geometry.elements.first)
    #expect(vertices.vectorCount == preview.vertices.count)
    #expect(triangles.primitiveCount == preview.triangleIndices.count / 3)
    #expect(triangles.primitiveCount < mesh.triangleIndices.count / 3)
}

@MainActor
@Test func explicitSurfaceSceneReplacesGeometryWhenSameDefinitionIsResampled() throws {
    let identity = UUID()
    let first = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -1...1,
        yDomain: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let second = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x"),
        xDomain: -1...1,
        yDomain: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let coordinator = SpaceSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ mesh: SpaceSurfaceMesh) {
        coordinator.install(
            mesh,
            selectedPoint: nil,
            spatialPoints: [],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            onCameraConfigurationChange: { _ in },
            viewportPreview: nil
        )
    }

    install(first)
    let firstNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("surface: z =") == true })
    let firstGeometry = try #require(firstNode.geometry)
    let firstCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    let firstCameraPosition = firstCamera.position
    install(second)
    let updatedNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("surface: z =") == true })
    let updatedGeometry = try #require(updatedNode.geometry)
    let updatedCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })

    #expect(first.identity == second.identity)
    #expect(first.renderRevision != second.renderRevision)
    #expect(firstNode === updatedNode)
    #expect(firstGeometry !== updatedGeometry)
    #expect(updatedCamera.position.x == firstCameraPosition.x)
    #expect(updatedCamera.position.y == firstCameraPosition.y)
    #expect(updatedCamera.position.z == firstCameraPosition.z)
}

@MainActor
@Test func explicitSurfaceSceneRemovesSpatialMarkersBeforeSkippingEmptyPointWork() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: -1...1,
        yDomain: -1...1,
        subdivisions: 2
    )
    let pointID = UUID()
    let spaceID = UUID()
    let point = GeometrySpatialPoint(
        id: pointID,
        label: "P",
        definition: SpatialFreePointDefinition(
            space: SpatialSpaceReference(spaceID),
            x: try ExactNumber(numerator: 1),
            y: try ExactNumber(numerator: 2),
            z: try ExactNumber(numerator: 3)
        )
    )
    let coordinator = SpaceSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ spatialPoints: [GeometrySpatialPoint<UUID>]) {
        coordinator.install(
            mesh,
            selectedPoint: nil,
            spatialPoints: spatialPoints,
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            onCameraConfigurationChange: { _ in },
            viewportPreview: nil
        )
    }

    install([point])
    #expect(coordinator.scene.rootNode.childNodes.flatMap(\.childNodes).contains { $0.name == "spatial point P" })
    install([])
    #expect(!coordinator.scene.rootNode.childNodes.flatMap(\.childNodes).contains { $0.name == "spatial point P" })
}

@MainActor
@Test func explicitSurfaceResetIsNotReplacedByThePreviousSavedCameraPose() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x^2 + y^2"),
        xDomain: -3...3,
        yDomain: -3...3,
        subdivisions: 8
    )
    let coordinator = SpaceSceneCoordinator()
    var resetRequest = UUID()
    let framePlotRequest = UUID()
    let oldSavedPose = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 40, y: 25, z: 30),
        target: CanvasPoint3D(x: 10, y: 5, z: -8),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 50
    )

    func install() {
        coordinator.install(
            mesh,
            selectedPoint: nil,
            spatialPoints: [],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: oldSavedPose,
            onCameraConfigurationChange: { _ in },
            viewportPreview: nil
        )
    }

    install()
    let camera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    let savedPosition = SIMD3(
        Float(oldSavedPose.position.x), Float(oldSavedPose.position.y), Float(oldSavedPose.position.z)
    )
    func scenePosition() -> SIMD3<Float> {
        SIMD3(Float(camera.position.x), Float(camera.position.y), Float(camera.position.z))
    }
    #expect(scenePosition() == savedPosition)

    resetRequest = UUID()
    install()
    let resetPosition = scenePosition()
    #expect(resetPosition != savedPosition)

    install()
    #expect(scenePosition() == resetPosition)
}

@MainActor
@Test func explicitSurfaceSceneRefreshesCachedDisplayExtentForNewMeshRevision() throws {
    let identity = UUID()
    let expression = try SpaceSurfaceExpressionParser.parse("0")
    let smallMesh = try SpaceSurfaceSampler().sample(
        expression, xDomain: -1...1, yDomain: -1...1, subdivisions: 2, identity: identity
    )
    let largeMesh = try SpaceSurfaceSampler().sample(
        expression, xDomain: -10...10, yDomain: -10...10, subdivisions: 2, identity: identity
    )
    let point = GeometrySpatialPoint(
        id: UUID(), label: "P",
        definition: SpatialFreePointDefinition(
            space: SpatialSpaceReference(UUID()),
            x: try ExactNumber(numerator: 1),
            y: try ExactNumber(numerator: 2),
            z: try ExactNumber(numerator: 3)
        )
    )
    let coordinator = SpaceSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ mesh: SpaceSurfaceMesh) {
        coordinator.install(
            mesh,
            selectedPoint: SpacePoint3D(x: 0, y: 0, z: 0),
            spatialPoints: [point],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            onCameraConfigurationChange: { _ in },
            viewportPreview: nil
        )
    }

    install(smallMesh)
    let firstMarker = try #require(coordinator.scene.rootNode.childNodes
        .flatMap(\.childNodes).first { $0.name == "spatial point P" })
    let firstMarkerRadius = try #require((firstMarker.geometry as? SCNSphere)?.radius)
    let firstSelected = try #require(coordinator.scene.rootNode.childNodes
        .first { $0.name?.hasPrefix("evaluated point") == true })
    let firstSelectedRadius = try #require((firstSelected.geometry as? SCNSphere)?.radius)

    install(largeMesh)
    let updatedMarker = try #require(coordinator.scene.rootNode.childNodes
        .flatMap(\.childNodes).first { $0.name == "spatial point P" })
    let updatedMarkerRadius = try #require((updatedMarker.geometry as? SCNSphere)?.radius)
    let updatedSelected = try #require(coordinator.scene.rootNode.childNodes
        .first { $0.name?.hasPrefix("evaluated point") == true })
    let updatedSelectedRadius = try #require((updatedSelected.geometry as? SCNSphere)?.radius)

    #expect(smallMesh.identity == largeMesh.identity)
    #expect(smallMesh.renderRevision != largeMesh.renderRevision)
    #expect(updatedMarkerRadius > firstMarkerRadius)
    #expect(updatedSelectedRadius > firstSelectedRadius)
}

@MainActor
@Test func parametricCurveSceneInstallsViewportPreviewWithoutRefittingCamera() throws {
    let mesh = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0"),
        parameterRange: -10...10,
        subdivisions: 20
    )
    let domain = try SpaceViewportSamplingDomain.make(
        cameraPosition: SIMD3(0, 0, 5), target: .zero, upDirection: SIMD3(0, 1, 0),
        projection: .perspective(verticalFieldOfViewRadians: .pi / 3),
        viewportPixels: SIMD2(200, 200), targetSideFraction: 0.2,
        depthPolicy: .init(nearScale: 0.25, farScale: 1.5)
    )
    let preview = try #require(SpaceViewportCurvePreview.make(from: mesh, clippedTo: domain))
    let coordinator = SpaceCurveSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ preview: SpaceViewportCurvePreview?) {
        coordinator.install(
            mesh,
            viewportPreview: preview,
            selectedPoint: nil,
            spatialPoints: [],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            onCameraConfigurationChange: { _ in }
        )
    }

    install(nil)
    let curveNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("curve:") == true })
    let initialPrimitiveCount = try #require(curveNode.geometry?.elements.first?.primitiveCount)
    let camera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    let initialCameraPosition = camera.position

    install(preview)
    let clippedPrimitiveCount = try #require(curveNode.geometry?.elements.first?.primitiveCount)

    #expect(initialPrimitiveCount == mesh.segmentCount)
    #expect(clippedPrimitiveCount == preview.segmentIndices.count / 2)
    #expect(clippedPrimitiveCount < initialPrimitiveCount)
    #expect(camera.position.x == initialCameraPosition.x)
    #expect(camera.position.y == initialCameraPosition.y)
    #expect(camera.position.z == initialCameraPosition.z)
}

@MainActor
@Test func parametricCurveSceneReplacesGeometryWhenSameDefinitionIsResampled() throws {
    let identity = UUID()
    let first = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0"),
        parameterRange: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let second = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "t"),
        parameterRange: -1...1,
        subdivisions: 2,
        identity: identity
    )
    let coordinator = SpaceCurveSceneCoordinator()
    let resetRequest = UUID()
    let framePlotRequest = UUID()

    func install(_ mesh: SpaceParametricCurveMesh) {
        coordinator.install(
            mesh,
            viewportPreview: nil,
            selectedPoint: nil,
            spatialPoints: [],
            resetRequest: resetRequest,
            framePlotRequest: framePlotRequest,
            cameraCommand: nil,
            showsReferenceGeometry: false,
            cameraConfiguration: nil,
            onCameraConfigurationChange: { _ in }
        )
    }

    install(first)
    let firstNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("curve:") == true })
    let firstGeometry = try #require(firstNode.geometry)
    let firstCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })
    let firstCameraPosition = firstCamera.position
    install(second)
    let updatedNode = try #require(coordinator.scene.rootNode.childNodes.first { $0.name?.hasPrefix("curve:") == true })
    let updatedGeometry = try #require(updatedNode.geometry)
    let updatedCamera = try #require(coordinator.scene.rootNode.childNodes.first { $0.camera != nil })

    #expect(first.identity == second.identity)
    #expect(first.renderRevision != second.renderRevision)
    #expect(firstNode === updatedNode)
    #expect(firstGeometry !== updatedGeometry)
    #expect(updatedCamera.position.x == firstCameraPosition.x)
    #expect(updatedCamera.position.y == firstCameraPosition.y)
    #expect(updatedCamera.position.z == firstCameraPosition.z)
}

@MainActor
@Test func canvasCameraConfigurationRejectsUnsupportedSpaceUpDirection() throws {
    let target = SCNNode()
    let camera = SCNNode()
    camera.camera = SCNCamera()
    let configuration = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 5, y: 4, z: 3),
        target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 1, y: 0, z: 0),
        verticalFieldOfViewDegrees: 50
    )

    #expect(!SpaceSceneCameraController.apply(configuration, cameraNode: camera, target: target))
}

@MainActor
@Test func canvasCameraConfigurationRejectsSceneKitFloatOverflowAndCollapsedPose() throws {
    let target = SCNNode()
    let camera = SCNNode()
    camera.camera = SCNCamera()
    let overflow = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 1e100, y: 4, z: 3),
        target: CanvasPoint3D(x: 0, y: 0, z: 0),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 50
    )
    #expect(!SpaceSceneCameraController.apply(overflow, cameraNode: camera, target: target))
    #expect(camera.position.x == 0)
    #expect(target.position.x == 0)

    let collapsedByFloatRounding = try CanvasCameraConfiguration3D(
        position: CanvasPoint3D(x: 1e10, y: 4, z: 3),
        target: CanvasPoint3D(x: 1e10 - 1, y: 4, z: 3),
        upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
        verticalFieldOfViewDegrees: 50
    )
    #expect(!SpaceSceneCameraController.apply(collapsedByFloatRounding, cameraNode: camera, target: target))
}

@MainActor
@Test func cameraZoomCommandsStayWithinVisibleDistanceBounds() {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.position = SCNVector3(900, 0, 0)

    SpaceSceneCameraController.apply(.zoomOut, cameraNode: camera, target: target)
    #expect(abs(camera.position.x) <= SpaceSceneCameraController.maximumDistance)

    camera.position = SCNVector3(2.1, 0, 0)
    SpaceSceneCameraController.apply(.zoomIn, cameraNode: camera, target: target)
    #expect(abs(camera.position.x) >= SpaceSceneCameraController.minimumDistance)
}

@MainActor
@Test func cameraOrbitButtonsStayOnTheSameSideOfThePole() {
    let target = SCNNode()
    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(1, 0.72, 1)

    for _ in 0..<20 {
        SpaceSceneCameraController.apply(.orbitUp, cameraNode: camera, target: target)
    }

    let elevation = atan2(
        Double(camera.position.y), hypot(Double(camera.position.x), Double(camera.position.z))
    )
    #expect(abs(elevation - (Double.pi / 2 - 5 * Double.pi / 180)) < 1e-5)
    #expect(camera.position.y > 0)

    SpaceSceneCameraController.apply(.orbitUp, cameraNode: camera, target: target)
    let clampedElevation = atan2(
        Double(camera.position.y), hypot(Double(camera.position.x), Double(camera.position.z))
    )
    #expect(abs(clampedElevation - elevation) < 1e-5)

    for _ in 0..<5 {
        SpaceSceneCameraController.apply(.orbitDown, cameraNode: camera, target: target)
    }
    #expect(camera.position.y > 0)
}

@MainActor
@Test func nativeCameraDistanceClampRestoresBothBounds() {
    let target = SCNNode()
    let camera = SCNNode()

    camera.position = SCNVector3(4_000, 0, 0)
    SpaceSceneCameraController.clampDistance(cameraNode: camera, target: target)
    #expect(abs(camera.position.x) == SpaceSceneCameraController.maximumDistance)

    camera.position = SCNVector3(0.25, 0, 0)
    SpaceSceneCameraController.clampDistance(cameraNode: camera, target: target)
    #expect(abs(camera.position.x) == SpaceSceneCameraController.minimumDistance)
}

@MainActor
@Test func cameraClipPlanesExpandForLargeSceneFits() {
    let camera = SCNCamera()

    SpaceSceneCameraController.configureClipPlanes(camera: camera, distance: 250_000)

    #expect(camera.zNear == 25)
    #expect(camera.zFar == 1_000_000)
    #expect(camera.zNear < 250_000)
    #expect(camera.zFar > 250_000)
}

@MainActor
@Test func cameraZoomUsesTheCurrentSceneFitScale() {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(250_000, 0, 0)
    SpaceSceneCameraController.recordFittedDistance(cameraNode: camera, target: target)

    SpaceSceneCameraController.apply(.zoomIn, cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 205_000) < 1)
    #expect(camera.camera!.zFar > 205_000)

    SpaceSceneCameraController.apply(.zoomOut, cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 250_100) < 1)

    camera.position = SCNVector3(2_000_000, 0, 0)
    SpaceSceneCameraController.clampDistance(cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 1_000_000) < 1)
}

@MainActor
@Test func cameraZoomScalesSmoothlyAndStopsAtFitBounds() {
    let target = SCNNode()
    let camera = SpaceCameraNode()
    camera.camera = SCNCamera()
    camera.position = SCNVector3(100, 0, 0)
    SpaceSceneCameraController.recordFittedDistance(cameraNode: camera, target: target)

    SpaceSceneCameraController.zoom(by: 0.5, cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 50) < 0.001)

    SpaceSceneCameraController.zoom(by: 0.0001, cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 2) < 0.001)
    #expect(camera.camera!.zFar > 0)

    SpaceSceneCameraController.zoom(by: .infinity, cameraNode: camera, target: target)
    #expect(abs(camera.position.x - 2) < 0.001)
}

@Test func pointerSelectionAcrossBothScriptBranchesReplacesTheWholePower() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
        .operation("+"),
        .superscript(base: [.symbol("y")], script: [.number("2")]),
    ])
    let baseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    let scriptEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: baseStart, focus: scriptEnd),
        in: formula,
        nodePaths: [[.item(0)], [.item(2)]]
    )
    #expect(expanded.anchor.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(expanded.focus.address == FormulaAddress(location: .sequenceGap(1)))

    let result = try formula.apply(.replace(expanded, with: [.number("3")]))
    #expect(result.formula.content == [
        .number("3"), .operation("+"),
        .superscript(base: [.symbol("y")], script: [.number("2")]),
    ])
}

@Test func reversePointerSelectionAcrossBothScriptBranchesPreservesDirection() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
    ])
    let baseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    let scriptEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: scriptEnd, focus: baseStart),
        in: formula,
        nodePaths: [[.item(0)]]
    )

    #expect(expanded.anchor.address == FormulaAddress(location: .sequenceGap(1)))
    #expect(expanded.focus.address == FormulaAddress(location: .sequenceGap(0)))
    let result = try formula.apply(.replace(expanded, with: [.number("3")]))
    #expect(result.formula.content == [.number("3")])
}

@Test func pointerSelectionInsideNestedPowerReplacesOnlyTheInnerPower() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [
            .superscript(base: [.symbol("y")], script: [.number("2")]),
        ]),
    ])
    let innerBaseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent, .item(0), .scriptBase],
        location: .sequenceGap(0)
    ))
    let innerExponentEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent, .item(0), .superscriptContent],
        location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: innerBaseStart, focus: innerExponentEnd),
        in: formula,
        nodePaths: [
            [.item(0)],
            [.item(0), .superscriptContent, .item(0)],
        ]
    )

    #expect(expanded.anchor.address == FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(0)
    ))
    #expect(expanded.focus.address == FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(1)
    ))
    let result = try formula.apply(.replace(expanded, with: [.number("3")]))
    #expect(result.formula.content == [
        .superscript(base: [.symbol("x")], script: [.number("3")]),
    ])
}

@Test func pointerSelectionAcrossNestedPowerAndOuterBaseReplacesTheOuterPower() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [
            .superscript(base: [.symbol("y")], script: [.number("2")]),
        ]),
    ])
    let outerBaseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    let innerExponentEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent, .item(0), .superscriptContent],
        location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: outerBaseStart, focus: innerExponentEnd),
        in: formula,
        nodePaths: [
            [.item(0)],
            [.item(0), .superscriptContent, .item(0)],
        ]
    )

    #expect(expanded.anchor.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(expanded.focus.address == FormulaAddress(location: .sequenceGap(1)))
    let result = try formula.apply(.replace(expanded, with: [.number("3")]))
    #expect(result.formula.content == [.number("3")])
}

@Test func pointerSelectionAcrossBothSubscriptBranchesReplacesTheWholeScript() throws {
    let formula = try Formula(content: [
        .subscripted(base: [.symbol("a")], script: [.symbol("i")]),
        .operation("+"),
        .symbol("b"),
    ])
    let baseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    let scriptEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .subscriptContent], location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: baseStart, focus: scriptEnd),
        in: formula,
        nodePaths: [[.item(0)]]
    )

    #expect(expanded.anchor.address == FormulaAddress(location: .sequenceGap(0)))
    #expect(expanded.focus.address == FormulaAddress(location: .sequenceGap(1)))
    let result = try formula.apply(.replace(expanded, with: [.symbol("n")]))
    #expect(result.formula.content == [.symbol("n"), .operation("+"), .symbol("b")])
}

@Test func pointerSelectionOfOnlyTheBaseKeepsTheExponentStructure() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
    ])
    let baseStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .scriptBase], location: .sequenceGap(0)
    ))
    let scriptStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(0)
    ))

    let selection = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: baseStart, focus: scriptStart),
        in: formula,
        nodePaths: [[.item(0)]]
    )
    #expect(selection.anchor.address == baseStart.address)
    #expect(selection.focus.address == scriptStart.address)
}

@Test func pointerSelectionOfOnlyTheExponentKeepsThePowerStructure() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
    ])
    let scriptStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(0)
    ))
    let scriptEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .superscriptContent], location: .sequenceGap(1)
    ))

    let selection = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: scriptStart, focus: scriptEnd),
        in: formula,
        nodePaths: [[.item(0)]]
    )
    #expect(selection.anchor.address == scriptStart.address)
    #expect(selection.focus.address == scriptEnd.address)
}

@Test func pointerSelectionFromOuterGroupStartRemovesTheCompletePower() throws {
    let formula = try Formula(content: [
        .group(delimiter: .parentheses, content: [
            .superscript(base: [.symbol("x")], script: [.number("2")]),
        ]),
        .operation("+"),
        .group(delimiter: .parentheses, content: [
            .superscript(base: [.symbol("y")], script: [.number("2")]),
        ]),
    ])
    let groupStart = try formula.position(at: FormulaAddress(
        path: [.item(0), .groupContent], location: .sequenceGap(0)
    ))
    let scriptEnd = try formula.position(at: FormulaAddress(
        path: [.item(0), .groupContent, .item(0), .superscriptContent],
        location: .sequenceGap(1)
    ))

    let expanded = SpacePointerSelection.expandCompleteScriptSelection(
        FormulaSelection(anchor: groupStart, focus: scriptEnd),
        in: formula,
        nodePaths: [
            [.item(0)], [.item(0), .groupContent, .item(0)],
            [.item(2)], [.item(2), .groupContent, .item(0)],
        ]
    )
    #expect(expanded.anchor.address == FormulaAddress(
        path: [.item(0), .groupContent], location: .sequenceGap(0)
    ))
    #expect(expanded.focus.address == FormulaAddress(
        path: [.item(0), .groupContent], location: .sequenceGap(1)
    ))

    let result = try formula.apply(.replace(expanded, with: [.number("3")]))
    #expect(result.formula.content == [
        .group(delimiter: .parentheses, content: [.number("3")]),
        .operation("+"),
        .group(delimiter: .parentheses, content: [
            .superscript(base: [.symbol("y")], script: [.number("2")]),
        ]),
    ])
}

@MainActor
@Test func cameraPanFollowsTheRotatedCameraPlane() {
    let right = SCNVector3(0, 0, -1)
    let up = SCNVector3(0.70710677, 0.70710677, 0)
    let panRight = SpaceSceneCameraController.panOffset(action: .panRight, right: right, up: up, amount: 4)
    let panUp = SpaceSceneCameraController.panOffset(action: .panUp, right: right, up: up, amount: 4)

    #expect(panRight?.x == 0)
    #expect(panRight?.y == 0)
    #expect(panRight?.z == -4)
    #expect(abs((panUp?.x ?? 0) - 2.828427) < 0.001)
    #expect(abs((panUp?.y ?? 0) - 2.828427) < 0.001)
    #expect(panUp?.z == 0)
    #expect(SpaceSceneCameraController.panOffset(action: .zoomIn, right: right, up: up, amount: 4) == nil)
}

@MainActor
@Test func spatialPointStoreSharesExactGeometryIdentityAcrossViews() throws {
    let store = SpaceSpatialPointStore()
    let point = try store.addPoint(x: "1.25", y: "-2", z: "3.5")

    #expect(store.points == [point])
    #expect(point.definition.space.key == store.space.id)
    #expect(point.definition.x == (try ExactNumber(numerator: 5, denominator: 4)))
    #expect(point.definition.y == (try ExactNumber(numerator: -2)))
    #expect(point.definition.z == (try ExactNumber(numerator: 7, denominator: 2)))

    let secondPoint = try store.addPoint(x: "0", y: "0", z: "0")
    #expect(secondPoint.label == "P2")
    try store.removePoint(point.id)
    #expect(store.points == [secondPoint])
    #expect(store.canUndo)
    #expect(!store.canRedo)
    try store.undo()
    #expect(Set(store.points.map(\.id)) == [point.id, secondPoint.id])
    #expect(store.canRedo)
    try store.redo()
    #expect(store.points == [secondPoint])

    let thirdPoint = try store.addPoint(x: "-1", y: "0", z: "1")
    #expect(thirdPoint.label == "P3")
    #expect(Set(store.points.map(\.label)) == ["P2", "P3"])

    let orderedStore = SpaceSpatialPointStore()
    for _ in 1...12 {
        _ = try orderedStore.addPoint(x: "0", y: "0", z: "0")
    }
    #expect(orderedStore.points.map(\.label) == (1...12).map { "P\($0)" })
}

@Test func exactSpatialCoordinatePresentationOmitsUnitDenominators() {
    #expect(SpaceSpatialPointCoordinates.exactText(20, 1) == "20")
    #expect(SpaceSpatialPointCoordinates.exactText(5, 4) == "5/4")
}

@Test func samplingStatusExplainsOmittedSampleCoverageAndGaps() {
    #expect(SpaceSamplingStatusDescription.coverage(
        omitted: 0,
        expected: 441,
        gaps: "cells touching undefined samples left open"
    ) == "0 undefined samples")
    #expect(SpaceSamplingStatusDescription.coverage(
        omitted: 21,
        expected: 441,
        gaps: "cells touching undefined samples left open"
    ) == "21 undefined samples (4.8%); cells touching undefined samples left open")
}

@Test func explicitSurfaceRejectsCoordinatesThatOverflowSceneKitFloat() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: 1e39...2e39,
        yDomain: -1...1,
        subdivisions: 8
    )

    #expect(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(Float(mesh.vertices[0].x).isInfinite)
    #expect(SpaceSurfaceSceneRepresentability.diagnostic(for: mesh)
        == "This surface exceeds the finite range or precision supported by the 3D display.")
}

@Test func parametricCurveRejectsSegmentsCollapsedBySceneKitFloat() throws {
    let definition = try SpaceParametricCurveExpressionParser.parse(
        x: "t^2", y: "0", z: "0"
    )
    let mesh = try SpaceParametricCurveSampler().sample(
        definition,
        parameterRange: 10_000_000_000...10_000_000_100,
        subdivisions: 100
    )

    #expect(mesh.vertices[0].x != mesh.vertices[1].x)
    #expect(mesh.displayCoordinateScale < 1)
    #expect(SpaceParametricCurveSceneRepresentability.diagnostic(for: mesh)
        == "This curve exceeds the finite range or precision supported by the 3D display.")
}

@Test func parametricCurveAllowsConstantSceneKitSegments() throws {
    let definition = try SpaceParametricCurveExpressionParser.parse(x: "0", y: "0", z: "0")
    let mesh = try SpaceParametricCurveSampler().sample(
        definition,
        parameterRange: 0...1,
        subdivisions: 4
    )

    #expect(mesh.segmentCount == 4)
    #expect(SpaceParametricCurveSceneRepresentability.diagnostic(for: mesh) == nil)
}

@Test func explicitSurfaceRejectsPlanarGridSpacingLostBySceneKitFloat() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: 1e20...(1e20 + 1e13),
        yDomain: -1...1,
        subdivisions: 8
    )

    let doubleCoordinates = Set(mesh.vertices.map(\.x))
    let sceneCoordinates = Set(doubleCoordinates.map(Float.init))
    #expect(doubleCoordinates.count == mesh.gridSideLength)
    #expect(sceneCoordinates.count < doubleCoordinates.count)
    #expect(SpaceSurfaceSceneRepresentability.diagnostic(for: mesh) != nil)
}

@Test func explicitSurfaceRejectsFloatGridCollapseEvenWhenUndefinedColumnIsOmitted() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("1 / (x - 100000000)"),
        xDomain: 100_000_000...(100_000_016),
        yDomain: -1...1,
        subdivisions: 8
    )

    #expect(mesh.omittedGridPoints == mesh.gridSideLength)
    #expect(Set(mesh.vertices.map(\.x)).count < mesh.gridSideLength)
    #expect(mesh.vertices.allSatisfy { Float($0.x).isFinite })
    #expect(SpaceSurfaceSceneRepresentability.diagnostic(for: mesh)
        == "This surface exceeds the finite range or precision supported by the 3D display.")
}

@Test func explicitSurfaceRejectsCoordinatesWhoseFittedCameraOverflowsSceneKitFloat() throws {
    let mesh = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("0"),
        xDomain: 2e38...3e38,
        yDomain: -1...1,
        subdivisions: 8
    )

    #expect(mesh.vertices.allSatisfy { Float($0.x).isFinite })
    #expect(SpaceSurfaceSceneRepresentability.diagnostic(for: mesh)
        == "This surface exceeds the finite range or precision supported by the 3D display.")
}
