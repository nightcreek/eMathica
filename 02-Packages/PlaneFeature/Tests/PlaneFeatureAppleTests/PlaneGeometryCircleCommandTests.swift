#if canImport(SwiftUI) && canImport(AppKit)
@testable import PlaneFeatureApple
import AppKit
import Formula
import Geometry
import MathSemantics
import PlaneFeature
import Testing

@MainActor
struct PlaneGeometryCircleCommandTests {
    @Test func physicalEnterCommitsTheCurrentCircleWithoutWaitingForPreview() throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let before = session.current.revision
        let commit: (PlaneGeometryCircleCommand) throws -> Void = {
            _ = try PlaneGeometryWorkspaceView.commitCircleCommand($0, in: &session)
        }
        for character in "circle((0,0),(3,4))" {
            let event = try Self.key(String(character))
            #expect(plot.handleWorkspaceFormulaKey(event, commitCircle: commit))
        }
        #expect(session.current.revision == before)
        #expect(plot.handleWorkspaceFormulaKey(try Self.key("\r", code: 36), commitCircle: commit))
        #expect(session.current.revision.rawValue == before.rawValue + 1)
        #expect(session.current.content.geometry.points.count == 2)
        let circle = try #require(session.current.content.geometry.circles.first)
        #expect(try session.current.content.geometry.evaluateCircle(circle.id).state
                == .regularCircle(radius: .number(try ExactNumber(numerator: 5))))
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.handleWorkspaceFormulaKey(try Self.key("\r", code: 76), commitCircle: commit))
        #expect(session.current.revision.rawValue == before.rawValue + 1)
    }

    @Test func unrelatedAndMalformedDraftsDoNotInvokeTheCircleCommit() throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        var commits = 0
        let commit: (PlaneGeometryCircleCommand) throws -> Void = { _ in commits += 1 }
        #expect(!plot.handleWorkspaceFormulaKey(try Self.key(","), commitCircle: commit))
        for character in "circle((0,0),(3,))" {
            _ = plot.handleWorkspaceFormulaKey(try Self.key(String(character)), commitCircle: commit)
        }
        #expect(!plot.confirmWorkspaceInput(commitCircle: commit))
        #expect(commits == 0)
        #expect(plot.isEditingWorkspaceFormula)
        plot.cancelWorkspaceDraft()
        #expect(!plot.isEditingWorkspaceFormula)
        let ordinary = try Formula(content: [.symbol("x"), .typedOperation(.lessThan), .number("1")])
        #expect(!PlaneGeometryCircleCommand.hasFormulaPrefix(ordinary))
        let function = try Formula(content: [.symbol("circle"),
            .group(delimiter: .parentheses, content: [.symbol("x")])])
        #expect(!PlaneGeometryCircleCommand.hasFormulaPrefix(function))
    }

    @Test func ordinarySingleParenthesisInputPreservesFormulaEditorNotation() throws {
        let normal = try PlaneWorkspaceModel()
        let bridged = try PlaneWorkspaceModel()
        normal.add(.explicit)
        bridged.add(.explicit)
        for char in "circle(x)" {
            let key = try Self.key(String(char))
            _ = normal.selectedPlot.handleWorkspaceFormulaKey(key)
            _ = bridged.selectedPlot.handleWorkspaceFormulaKey(key, commitCircle: { _ in
                Issue.record("Ordinary notation must not create geometry")
            })
        }
        #expect(normal.selectedPlot.host.currentEditingFormula.content
                == bridged.selectedPlot.host.currentEditingFormula.content)
    }

    private static func key(_ text: String, code: UInt16 = 0) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                     timestamp: 0, windowNumber: 0, context: nil, characters: text,
                                     charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    @Test func commitsExactCenterThroughCircleAndArchivesBothDisplayIdentities() throws {
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let before = session.current.revision
        let circle = try PlaneGeometryWorkspaceView.commitCircleCommand("圆（（0，0），（3，4））", in: &session)
        let after = session.current
        #expect(after.revision.rawValue == before.rawValue + 1)
        #expect(after.content.geometry.points.count == 2)
        #expect(after.content.geometry.circles.map(\.id) == [circle])
        let five = try ExactNumber(numerator: 5)
        #expect(try after.content.geometry.evaluateCircle(circle).state == .regularCircle(radius: .number(five)))
        let first = try #require(after.content.views[0].circleDisplayInstances[circle])
        let second = try #require(after.content.views[1].circleDisplayInstances[circle])
        #expect(first != second)
        let archive = try session.validateArchiveSnapshotForPublication()
        let reopened = try PlaneGeometryDocumentArchiveAdmission.open(archive).installEditable()
        // Archive encoding canonicalizes point order by identity; coordinates, labels,
        // references and per-view display identities must survive, not insertion order.
        let beforeByID = Dictionary(uniqueKeysWithValues: after.content.geometry.points.map { ($0.id, $0) })
        let reopenedByID = Dictionary(uniqueKeysWithValues: reopened.current.content.geometry.points.map { ($0.id, $0) })
        #expect(reopenedByID == beforeByID)
        #expect(reopened.current.content.geometry.circles == after.content.geometry.circles)
        #expect(reopened.current.content.views == after.content.views)
        _ = try session.undo(basedOn: session.current.revision)
        #expect(session.current.content.geometry.circles.isEmpty)
        #expect(session.current.content.geometry.points.isEmpty)
        _ = try session.redo(basedOn: session.current.revision)
        #expect(session.current.content == after.content)
    }

    @Test func radicalAndZeroRadiusFollowExistingGeometrySemantics() throws {
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let radical = try PlaneGeometryWorkspaceView.commitCircleCommand("CiRcLe((0, 0), (1, 1))", in: &session)
        let result = try session.current.content.geometry.evaluateCircle(radical)
        guard case .regularCircle(let radius) = result.state else {
            Issue.record("Expected an exact regular circle"); return
        }
        let two = try ExactNumber(numerator: 2)
        #expect(radius == .unary(.squareRoot, .number(two)))
        let degenerate = try PlaneGeometryWorkspaceView.commitCircleCommand("圆((-1/2, +2), (-1/2, 2))", in: &session)
        let zero = try ExactNumber(numerator: 0)
        #expect(try session.current.content.geometry.evaluateCircle(degenerate).state == .degenerateZeroRadius(radius: zero))
    }

    @Test func selectedCircleCutUsesExactThresholdAndDoesNotAdvanceDocument() throws {
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let first = try PlaneGeometryWorkspaceView.commitCircleCommand("圆((2,1),(4,1))", in: &session)
        let other = try PlaneGeometryWorkspaceView.commitCircleCommand("圆((-3,0),(-2,0))", in: &session)
        let before = session.current
        for input in [" x < 0 ", "x<=0", "x≤0"] {
            let cut = try PlaneGeometryHalfPlaneCommand(input)
            #expect(PlaneGeometryWorkspaceView.previewCut(cut, circleID: first, in: session)?.isEmptyDiskIntersection == true)
            #expect(PlaneGeometryWorkspaceView.previewCut(cut, circleID: other, in: session)?.isEmptyDiskIntersection == false)
        }
        for input in ["y > -1/2", "y>=+1/2", "y≥+1/2"] {
            let cut = try PlaneGeometryHalfPlaneCommand(input)
            #expect(PlaneGeometryWorkspaceView.previewCut(cut, circleID: first, in: session)?.isEmptyDiskIntersection == false)
        }
        for input in ["x=0", "x<1/0", "x<1<2", "x< y", "x<0 && y>0", "z<0", String(repeating:" ", count:257)+"x<0"] {
            #expect(throws: (any Error).self) { try PlaneGeometryHalfPlaneCommand(input) }
        }
        #expect(session.current.revision == before.revision)
        #expect(session.current.content == before.content)
    }

    @Test func acceptsObliqueGeometryCutsWithoutPublishingAnObject() throws {
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let circle = try PlaneGeometryWorkspaceView.commitCircleCommand("圆((2,1),(4,1))", in: &session)
        let before = session.current
        for input in ["2x-y>-1/2", "x+y≤3", "0.5*x+1/2y>=1.5", "y−x<-1"] {
            let command = try PlaneGeometryHalfPlaneCommand(input)
            #expect(PlaneGeometryWorkspaceView.previewCut(command, circleID: circle, in: session)?.isEmptyDiskIntersection == false)
        }
        let excludesCircle = try PlaneGeometryHalfPlaneCommand("x+y<-5")
        #expect(PlaneGeometryWorkspaceView.previewCut(excludesCircle, circleID: circle, in: session)?.isEmptyDiskIntersection == true)
        for input in ["x^2+y<3", "xy<3", "0x+0y<1", "x+x<1", "x+y<1/0", "x+y<1 0", "x+y<0 && y>0"] {
            #expect(throws: (any Error).self) { try PlaneGeometryHalfPlaneCommand(input) }
        }
        #expect(session.current.revision == before.revision)
        #expect(session.current.content == before.content)
    }

    @Test func rejectsInvalidCommandsWithoutPublishingAnyGeometryOrHistory() throws {
        var session = try PlaneGeometryWorkspaceView.makeEmptySession()
        let before = session.current
        for input in ["circle((0,0),(1/0,0))", "circle((0,0),(3,4)) + 1", "x^2", "circle((0,0),(3,))",
                      "circle((0,0),(9223372036854775808,4))", String(repeating: " ", count: 257)] {
            #expect(throws: (any Error).self) {
                try PlaneGeometryWorkspaceView.commitCircleCommand(input, in: &session)
            }
        }
        #expect(session.current.revision == before.revision)
        #expect(session.current.content == before.content)
        #expect(!session.canUndo)
    }
}
#endif


@Test @MainActor func geometryToolbarOffersDistinctCircleAndObjectRoutes() {
    var opened: [PlaneGeometryToolDestination] = []
    let menu = PlaneGeometryToolDestination.toolbarMenu { opened.append($0) }
    #expect(menu.id == "plane-geometry-tools")
    #expect(menu.glyph == .text("几何"))
    #expect(menu.items.map(\.id) == ["plane-geometry-circle", "plane-geometry-point"])
    #expect(menu.items.map(\.isEnabled) == [true, true])
    #expect(opened.isEmpty)
    for item in menu.items { item.action() }
    #expect(opened == [.newCircle, .workspace])
}
