#if os(macOS)
import AppKit
import Foundation
import Formula
import MathKeyboard
import Testing
@testable import PlaneFeatureApple

@MainActor
struct PlaneKeyboardDiagnosticsTests {
    private func caret(in plot: PlaneRealtimePlotModel) -> FormulaAddress? {
        guard case .caret(let position) = plot.host.selection else { return nil }
        return position.address
    }

    private func event(_ text:String,_ code:UInt16,flags:NSEvent.ModifierFlags=[] ) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
            context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code))
    }

    @Test(arguments:[FormulaComparisonOperator.lessThanOrEqual,.greaterThanOrEqual])
    func physicalAsciiComparisonFusesInPlaceAndExportsThePipeline(_ inclusive:FormulaComparisonOperator) throws {
        let symbol=inclusive == .lessThanOrEqual ? "<" : ">"

        let workspace=try PlaneWorkspaceModel()
        workspace.toggleKeyboardLogging()
        let plot=workspace.selectedPlot
        plot.beginWorkspaceDraft()
        for (text,code) in [("x",UInt16(7)),(symbol,symbol == "<" ? UInt16(43):47),("=",24),("0",29)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,code)))
        }
        plot.receiveKeyboardIntent(.confirm)
        let expected: [FormulaNode] = [.symbol("x"), .typedOperation(inclusive.notationOperator), .number("0")]
        #expect(plot.committedNotation(for:.explicitFunction)?.content == expected)
        #expect(plot.workspaceRegion != nil)
        let bytes=try workspace.keyboardDiagnostics.dataForExport()
        let dump=try #require(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        let raw=try #require(dump["events"] as? [[String:Any]])
        #expect(raw.contains { ($0["glyph"] as? String) == "=" && ($0["phase"] as? String) == "physical" })
        #expect(raw.contains { ($0["action"] as? String) == "accepted" && ($0["phase"] as? String) == "commit" })
        #expect(raw.contains { ($0["phase"] as? String) == "intent.physical" })
        #expect(raw.contains { ($0["phase"] as? String) == "intent.screen" })
        #expect(raw.contains { (($0["after"] as? [String:Any])?["topLevel"] as? String)?.contains("\(inclusive)") == true })
    }

    @Test func shiftedFallbackUnicodeAndPlainEqualsStayDifferent() throws {
        let workspace=try PlaneWorkspaceModel()
        let plot=workspace.selectedPlot
        plot.beginWorkspaceDraft()
        #expect(try plot.handleWorkspaceFormulaKey(event("x",7)))
        #expect(try plot.handleWorkspaceFormulaKey(event("",47,flags:.shift)))
        #expect(try plot.handleWorkspaceFormulaKey(event("0",29)))
        #expect(plot.host.currentEditingFormula.content == [.symbol("x"), .typedOperation(.greaterThan), .number("0")])
        plot.cancelWorkspaceDraft()
        plot.beginWorkspaceDraft()
        for (s,k) in [("x",UInt16(7)),("≥",47),("0",29)] { #expect(try plot.handleWorkspaceFormulaKey(event(s,k))) }
        #expect(plot.host.currentEditingFormula.content == [.symbol("x"), .typedOperation(.greaterThanOrEqual), .number("0")])
        plot.cancelWorkspaceDraft()
        plot.beginWorkspaceDraft()
        for (s,k) in [("y",UInt16(16)),("=",24),("x",7)] { #expect(try plot.handleWorkspaceFormulaKey(event(s,k))) }
        #expect(plot.host.currentEditingFormula.content == [.symbol("y"), .typedOperation(.equal), .symbol("x")])
        #expect(plot.workspaceDraftRegion == nil)
        #expect(workspace.keyboardDiagnostics.entries.isEmpty)
    }

    @Test(arguments:[FormulaComparisonOperator.equal,.lessThan,.greaterThan])
    func comparisonEditsUseOrdinarySequenceGaps(_ relation:FormulaComparisonOperator) throws {
        let plot=try PlaneWorkspaceModel().selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(relation))
        plot.handleFormulaArrow(.left,extending:false)
        plot.receiveKeyboardIntent(.deleteBackward)
        plot.receiveKeyboardIntent(.insertSymbol("y"))
        plot.handleFormulaArrow(.right,extending:false)
        #expect(caret(in: plot) == .init(location:.sequenceGap(2)))
        #expect(try plot.handleWorkspaceFormulaKey(event("1",18)))
        let expected: [FormulaNode] = [.symbol("y"), .typedOperation(relation.notationOperator), .number("1")]
        #expect(plot.host.currentEditingFormula.content == expected)
        if relation == .equal {
            #expect(plot.workspaceDraftRegion == nil)
            var host=plot.host
            _=host.resolveCurrentEditingFormula()
            #expect(host.acceptedFunctionDefinition != nil)
        } else {
            #expect(plot.workspaceDraftRegion != nil)
            #expect(plot.commitWorkspaceDraft())
            #expect(plot.workspaceRegion != nil)
            #expect(!plot.authoringStatus.contains("curve component"))
        }
    }

    @Test func shiftedPunctuationFallbackDoesNotBecomeDigitsOrWrongBrackets() throws {
        let plot=try PlaneWorkspaceModel().selectedPlot
        plot.beginWorkspaceDraft()
        #expect(try plot.handleWorkspaceFormulaKey(event("x",7)))
        #expect(try plot.handleWorkspaceFormulaKey(event("",22,flags:.shift)))
        #expect(try plot.handleWorkspaceFormulaKey(event("2",19)))
        #expect(plot.host.currentEditingFormula.content == [.superscript(base:[.symbol("x")],script:[.number("2")])])
        plot.cancelWorkspaceDraft()
        plot.beginWorkspaceDraft()
        #expect(try plot.handleWorkspaceFormulaKey(event("",33,flags:.shift)))
        #expect(try plot.handleWorkspaceFormulaKey(event("x",7)))
        #expect(plot.host.currentEditingFormula.content == [.group(delimiter:.braces,content:[.symbol("x")])])
    }

    @Test func rightEdgeAppendsArithmeticInsideEqualityAndKeepsLogsUseful() throws {
        let ws = try PlaneWorkspaceModel()
        ws.toggleKeyboardLogging()
        let plot = ws.selectedPlot
        plot.beginWorkspaceDraft()
        for (s,k) in [("y",UInt16(16)),("=",24),("x",7)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(s,k)))
        }
        plot.handleFormulaArrow(.left,extending:false)
        #expect(ws.keyboardDiagnostics.entries.contains { $0.phase == "selection" && $0.action == "arrow.left" })
        plot.handleFormulaArrow(.right,extending:false)
        #expect(caret(in: plot) == .init(location:.sequenceGap(3)))
        #expect(try plot.handleWorkspaceFormulaKey(event("+",24,flags:.shift)))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        let expected: [FormulaNode] = [.symbol("y"), .typedOperation(.equal),
            .symbol("x"), .typedOperation(.add), .number("1")]
        #expect(plot.host.currentEditingFormula.content == expected)
        var resolved = plot.host
        _ = resolved.resolveCurrentEditingFormula()
        #expect(resolved.acceptedFunctionDefinition != nil)
        #expect(plot.workspaceDraftRegion == nil)
        #expect(caret(in: plot)?.path == [])
    }

    @Test func plainPhysicalEqualsPreviewsAndCommitsAsACurve() async throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        for (s,k) in [("y",UInt16(16)),("=",24),("x",7),("",36)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(s,k)))
        }
        for _ in 0..<100 where plot.isEditingWorkspaceFormula {
            try await Task.sleep(for:.milliseconds(15))
        }
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.workspaceRegion == nil)
        #expect(plot.host.acceptedFunctionDefinition != nil)
        #expect(workspace.objectRows.count == 1)
        let archive = try workspace.makeArchive()
        let reopened = try PlaneWorkspaceModel()
        try await reopened.restoreArchive(archive)
        #expect(reopened.selectedPlot.host.currentEditingFormula.content == [.symbol("y"), .typedOperation(.equal), .symbol("x")])
        #expect(reopened.selectedPlot.host.acceptedFunctionDefinition != nil)
    }

    @Test func optionDeadKeyAndMultiCharacterInputDoNotFallBackToWrongSymbols() throws {
        let plot=try PlaneWorkspaceModel().selectedPlot
        plot.beginWorkspaceDraft()
        #expect(!(try plot.handleWorkspaceFormulaKey(event("",22,flags:.option))))
        #expect(!(try plot.handleWorkspaceFormulaKey(event("ab",7))))
        #expect(!(try plot.handleWorkspaceFormulaKey(event("",19,flags:.shift))))
        #expect(plot.host.currentEditingFormula.content.isEmpty)
    }

    @Test func shiftSelectionReplacesRelationWithoutChangingItsOperands() throws {
        let plot = try PlaneWorkspaceModel().selectedPlot
        plot.beginWorkspaceDraft()
        for (text,key) in [("x",UInt16(7)),("<",43),("1",18)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,key)))
        }
        plot.handleFormulaArrow(.left,extending:false)
        plot.handleFormulaArrow(.left,extending:true)
        plot.receiveKeyboardIntent(.insertComparison(.greaterThanOrEqual))
        #expect(plot.host.currentEditingFormula.content == [.symbol("x"), .typedOperation(.greaterThanOrEqual), .number("1")])
        #expect(caret(in: plot) == .init(location:.sequenceGap(2)))
        plot.receiveKeyboardIntent(.deleteBackward)
        #expect(plot.host.currentEditingFormula.content == [.symbol("x"), .number("1")])
    }

    @Test func radicalsAndFractionsKeepTheirBranchesBesideLinearRelation() throws {
        let plot = try PlaneWorkspaceModel().selectedPlot
        plot.beginWorkspaceDraft()
        for (text,key) in [("y",UInt16(16)),("=",24),("√",0),("x",7)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,key)))
        }
        if case .squareRoot? = plot.host.currentEditingFormula.content.last {} else { Issue.record("Missing radical") }
        #expect(caret(in: plot)?.path.contains(.radicand) == true)
        plot.cancelWorkspaceDraft()
        plot.beginWorkspaceDraft()
        for (text,key) in [("y",UInt16(16)),("=",24),("1",18),("/",44),("2",19)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,key)))
        }
        #expect(plot.host.currentEditingFormula.content == [.symbol("y"), .typedOperation(.equal),
            .fraction(numerator: [.number("1")], denominator: [.number("2")])])
        #expect(caret(in: plot)?.path.contains(.denominator) == true)
    }

    @Test func onePhysicalBackspaceDeletesMinusFromThePowerBaseEdgeAndUndoRestoresIt() throws {
        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        for (text, key) in [("-",UInt16(27)),("x",7),("^",22),("2",19)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,key)))
        }
        plot.handleFormulaArrow(.right,extending:false)
        for (text, key) in [("+",UInt16(24)),("y",16),("=",24),("1",18)] {
            #expect(try plot.handleWorkspaceFormulaKey(event(text,key)))
        }
        let original = plot.host.currentEditingFormula.content
        for _ in 0..<8 { plot.handleFormulaArrow(.left,extending:false) }
        #expect(caret(in: plot)?.path.last == .scriptBase)
        #expect(caret(in: plot)?.location == .sequenceGap(0))
        #expect(try plot.handleWorkspaceFormulaKey(event("",51)))
        #expect(plot.host.currentEditingFormula.content == Array(original.dropFirst()))
        plot.receiveKeyboardIntent(.undo)
        #expect(plot.host.currentEditingFormula.content == original)
    }

    @Test func localLogIsBoundedCanPauseAndCanClear() throws {
        let buffer=PlaneKeyboardDiagnostics(enabled:true,limit:2)
        let v=PlaneKeyboardDiagnostics.Snapshot(notation:"x",topLevel:"formula",caret:"root",state:"none",authoring:"")
        let id=UUID()
        for _ in 0..<3 { buffer.append(row:id,phase:"intent",action:"x",before:v,after:v) }
        #expect(buffer.entries.map(\.sequence)==[2,3])
        #expect(buffer.dropped==1)
        buffer.enabled=false
        buffer.append(row:id,phase:"intent",action:"z",before:v,after:v)
        #expect(buffer.entries.count==2)
        buffer.clear()
        #expect(buffer.entries.isEmpty && buffer.dropped==0)
    }
}
#endif
