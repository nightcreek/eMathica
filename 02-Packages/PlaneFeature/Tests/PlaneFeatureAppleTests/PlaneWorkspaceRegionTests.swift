#if os(macOS)
import Foundation
import Formula
import MathKeyboard
import MathSemantics
import Testing
@testable import PlaneFeatureApple

@MainActor
struct PlaneWorkspaceRegionTests {
    @Test func existingKeyboardAndConfirmCreateRegionInsteadOfFunction() throws {
        let workspace=try PlaneWorkspaceModel()
        let plot=workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.greaterThan))
        plot.receiveKeyboardIntent(.insertNumber("0"))
        #expect(plot.isEditingWorkspaceFormula)
        #expect(plot.workspaceRegion == nil)
        #expect(plot.workspaceDraftRegion != nil)
        plot.receiveKeyboardIntent(.confirm)
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.workspaceRegion != nil)
        #expect(plot.activeSamplingTicket == nil)
        #expect(workspace.layers.isEmpty)
        let archive=try workspace.makeArchive()
        #expect(archive.curves.count==1)
        #expect(archive.curves.first?.formulas["explicitFunction"] != nil)
    }

    @Test func confirmedRegionAppearsInObjectsAndSurvivesAddingAnotherRow() async throws {
        let workspace=try PlaneWorkspaceModel()
        let region=workspace.selectedPlot, id=region.workspaceObjectID
        region.beginWorkspaceDraft()
        region.receiveKeyboardIntent(.insertSymbol("x"))
        region.receiveKeyboardIntent(.insertComparison(.greaterThan))
        region.receiveKeyboardIntent(.insertNumber("0"))
        #expect(workspace.objectRows.isEmpty)
        region.receiveKeyboardIntent(.confirm)
        #expect(workspace.objectRows.map(\.id)==[id])
        #expect(workspace.objectRows.first?.isRegion==true)

        workspace.toggleVisibility(id)
        #expect(workspace.objectRows.first?.isVisible==false)
        workspace.add(.explicit)
        #expect(workspace.objectRows.map(\.id)==[id])
        #expect(workspace.selectedID != id)
        workspace.select(id)
        #expect(workspace.selectedID==id)
        #expect(region.isEditingWorkspaceFormula)
        region.cancelWorkspaceDraft()

        let archive=try workspace.makeArchive()
        let decoded=try JSONDecoder().decode(PlaneWorkspaceArchive.self,from:JSONEncoder().encode(archive))
        let restored=try PlaneWorkspaceModel()
        try await restored.restoreArchive(decoded)
        #expect(restored.objectRows.map(\.id)==[id])
        #expect(restored.objectRows.first?.name?.hasPrefix("集合")==true)
        #expect(restored.objectRows.first?.isVisible==false)
    }

    @Test func restoreARegionAndLeaveAnOrdinaryFunctionOnOriginalRoute() async throws {
        let workspace=try PlaneWorkspaceModel()
        let plot=workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThanOrEqual))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        #expect(plot.commitWorkspaceDraft())
        let archive=try workspace.makeArchive()
        let restored=try PlaneWorkspaceModel()
        try await restored.restoreArchive(archive)
        #expect(restored.selectedPlot.workspaceRegion != nil)
        let ordinary=try PlaneRealtimePlotModel(workspaceID:UUID(),initialFormulas:[.explicitFunction:try Formula(content:[.symbol("x")])],resourceActivityObserver:nil)
        #expect(ordinary.workspaceRegion == nil)
        #expect(ordinary.host.functionDefinitionBasis != nil)
    }

    @Test func explicitPowerEpigraphAndDiskIntersectionRespectTypedNotation() throws {
        let (sx,_)=try SymbolScope().addingDeclaration(named:"x")
        let (scope,_)=try sx.addingDeclaration(named:"y")
        func condition(_ op:FormulaComparisonOperator,_ lhs:[FormulaNode],_ rhs:[FormulaNode])->FormulaNode {
            .condition(.comparison(op,lhs:lhs,rhs:rhs))
        }
        let x=FormulaNode.symbol("x"),y=FormulaNode.symbol("y"),z=FormulaNode.number("0"),one=FormulaNode.number("1")
        let epi=try Formula(content:[condition(.greaterThan,[y],[.superscript(base:[x],script:[x])])])
        if case .supported = PlaneRealtimePlotModel.regionRoute(epi,in:scope) {} else { Issue.record("epigraph should route to a region") }
        let disk=condition(.lessThan,[.superscript(base:[x],script:[.number("2")]),.typedOperation(.add),.superscript(base:[y],script:[.number("2")])],[one])
        let both=try Formula(content:[.condition(.allOf([disk,condition(.lessThan,[x],[z])]))])
        if case .supported = PlaneRealtimePlotModel.regionRoute(both,in:scope) {} else { Issue.record("intersection should route to a region") }
        let unsupported=try Formula(content:[condition(.greaterThan,[y],[.sine(argument:[x])])])
        if case .unsupported = PlaneRealtimePlotModel.regionRoute(unsupported,in:scope) {} else { Issue.record("unimplemented inequality must not route as an ordinary curve") }
        let ordinary=try Formula(content:[x])
        if case .notRegion = PlaneRealtimePlotModel.regionRoute(ordinary,in:scope) {} else { Issue.record("ordinary function policy was changed") }
    }
}
#endif
