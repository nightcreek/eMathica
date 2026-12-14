import DocumentModel
import Formula
import Foundation
import Persistence
import SpaceFeature
@testable import SpaceFeatureApple
import Testing

@MainActor
@Test func embeddedSpaceRoundTripIsolatesTwoDocumentsAndDoesNotAdoptStandaloneFilePaths() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let first = SpaceWorkspaceSession()
    first.mode = .parametricCurve
    let curve = try SpaceParametricCurveDocument(
        xFormula: Formula(content: [.symbol("t")]),
        yFormula: Formula(content: [.number("1")]),
        zFormula: Formula(content: [.number("3")]),
        parameterLowerFormula: SpaceFormulaRealParser.parseFormula("-2"),
        parameterUpperFormula: SpaceFormulaRealParser.parseFormula("2"), subdivisions: 16
    )
    try first.pointStore.replaceParametricCurveDocument(curve)
    let firstPoint = try first.pointStore.addPoint(x: "1", y: "2", z: "3")
    let standalone = directory.appendingPathComponent("standalone.emathica")
    try await first.pointStore.save(to: standalone)
    let originalStandaloneBytes = try Data(contentsOf: standalone)

    let second = SpaceWorkspaceSession()
    let secondPoint = try second.pointStore.addPoint(x: "4", y: "5", z: "6")
    let firstCapture = try first.captureEmbeddedSnapshot()
    let secondCapture = try second.captureEmbeddedSnapshot()

    func reopen(_ value: SpaceEmbeddedWorkspaceSnapshot, filename: String) throws -> SpaceWorkspaceSession {
        let resource = directory.appendingPathComponent(filename)
        try Data(SnapshotArchive.encode(value.document)).write(to: resource, options: .atomic)
        let payload = try SnapshotArchive.decodeTransfer(Array(Data(contentsOf: resource)))
        return try SpaceWorkspaceSession(embeddedSnapshot: .init(document: payload, mode: value.mode))
    }

    let reopenedFirst = try reopen(firstCapture, filename: "first.space-snapshot")
    let reopenedSecond = try reopen(secondCapture, filename: "second.space-snapshot")
    #expect(reopenedFirst.mode == .parametricCurve)
    #expect(reopenedFirst.pointStore.points == [firstPoint])
    #expect(reopenedFirst.pointStore.parametricCurveDocument == curve)
    #expect(reopenedSecond.mode == .explicitSurface)
    #expect(reopenedSecond.pointStore.points == [secondPoint])
    #expect(reopenedSecond.pointStore.parametricCurveDocument == nil)
    #expect(try reopenedFirst.captureEmbeddedSnapshot().document == firstCapture.document)
    #expect(try reopenedSecond.captureEmbeddedSnapshot().document == secondCapture.document)
    #expect(firstCapture.document.documentID != secondCapture.document.documentID)
    #expect(reopenedFirst.pointStore.activeDestination == nil)
    #expect(reopenedFirst.pointStore.documentURL == nil)
    #expect(first.pointStore.documentURL == standalone.standardizedFileURL)
    _ = try reopenedFirst.pointStore.addPoint(x: "7", y: "8", z: "9")
    #expect(first.pointStore.points == [firstPoint])
    #expect(reopenedSecond.pointStore.points == [secondPoint])
    #expect(try Data(contentsOf: standalone) == originalStandaloneBytes)
}

@MainActor
@Test func embeddedSpaceRejectsMissingManifestAndTruncatedPayload() throws {
    let original = SpaceWorkspaceSession()
    _ = try original.pointStore.addPoint(x: "1", y: "0", z: "0")
    let captured = try original.captureEmbeddedSnapshot()
    let bytes = try SnapshotArchive.encode(captured.document)
    #expect(throws: (any Error).self) {
        _ = try SnapshotArchive.decodeTransfer(Array(bytes.dropLast()))
    }
    let geometryOnly = DocumentSnapshot(documentID: captured.document.documentID,
        revision: captured.document.revision, content: captured.document.content.filter {
            !$0.identifier.hasPrefix("space.")
        })
    #expect(throws: SpaceSpatialPointStoreError.incompleteSpaceDocument) {
        _ = try SpaceWorkspaceSession(embeddedSnapshot: .init(document: geometryOnly, mode: .implicitSurface))
    }
}
