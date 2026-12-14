@testable import PlaneFeatureApple
import CanvasCore
import Formula
import MathKeyboard
import Testing

@MainActor
struct PlaneKeyboardPiecewiseTemplateTests {
    @Test func plotsBothScreenshotBranchesAndRestoresTheArchive() async throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        let key = try #require(MathKeyboardKeyCatalog.functionLayer.first { $0.id == "cases" })
        plot.receiveKeyboardIntent(try #require(MathKeyboardKeyCatalog.intent(for: key, in: MathKeyboardState())))
        func activate(_ slot: FormulaTemplateBranch) throws {
            let position = try plot.host.currentEditingFormula.position(
                at: FormulaAddress(path: [.item(0), .templateBranch(slot)], location: .sequenceGap(0))
            )
            plot.send(.selectionChange(.caret(position)))
        }

        try activate(.caseValue(0))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        try activate(.caseCondition(0))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThan))
        // Physical typing must preview even before the input run is committed.
        plot.send(.typedGrapheme("1"))
        #expect(plot.host.hasActiveTypedRun)
        for _ in 0..<180 {
            if plot.workspaceDraftCurve?.paths.count == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(plot.workspaceDraftCurve?.paths.count == 1)
        #expect(plot.host.hasActiveTypedRun)
        #expect(!plot.workspaceHasPiecewiseCurve)
        #expect(!plot.commitWorkspaceDraft())
        #expect(!plot.workspaceHasPiecewiseCurve)
        try activate(.caseValue(1))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertOperator(.subtract))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try activate(.caseCondition(1))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.greaterThan))
        plot.receiveKeyboardIntent(.insertNumber("2"))

        for _ in 0..<180 {
            if (plot.workspaceDraftCurve?.paths.count ?? 0) >= 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect((plot.workspaceDraftCurve?.paths.count ?? 0) >= 2)
        #expect(plot.commitWorkspaceDraft())
        #expect(plot.workspaceHasPiecewiseCurve)
        for _ in 0..<180 {
            if plot.frame.curve.paths.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(plot.frame.curve.paths.count >= 2)
        let archive = try workspace.makeArchive()
        let record = try #require(archive.curves.first { $0.id == plot.workspaceObjectID })
        #expect(record.formulas[PlaneCurveAuthoringComponent.explicitFunction.rawValue]?.content == plot.host.currentEditingFormula.content)
        try await workspace.restoreArchive(archive)
        let restored = workspace.selectedPlot
        #expect(restored.workspaceHasPiecewiseCurve)
        for _ in 0..<180 {
            if restored.frame.curve.paths.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(restored.frame.curve.paths.count >= 2)
        await workspace.cancelSamplingForHostDeparture()
    }
    @Test func previewsACompleteLaterRowAndCancelsWithoutSavingIt() async throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertNamedOperation(.cases))
        func select(_ branch: FormulaTemplateBranch) throws {
            let caret = try plot.host.currentEditingFormula.position(
                at: FormulaAddress(path: [.item(0), .templateBranch(branch)], location: .sequenceGap(0))
            )
            plot.send(.selectionChange(.caret(caret)))
        }
        try select(.caseValue(1))
        plot.receiveKeyboardIntent(.insertNumber("3"))
        #expect(plot.workspaceDraftCurve == nil)
        try select(.caseCondition(1))
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.greaterThan))
        plot.receiveKeyboardIntent(.insertNumber("0"))
        for _ in 0..<180 {
            if plot.workspaceDraftCurve?.paths.count == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(plot.workspaceDraftCurve?.paths.count == 1)
        plot.cancelWorkspaceDraft()
        #expect(plot.workspaceDraftCurve == nil)
        #expect(!plot.workspaceHasPiecewiseCurve)
        await workspace.cancelSamplingForHostDeparture()
    }

}
