@testable import PlaneFeatureApple
import AppKit
import PlaneFeature
import Sampling
import Formula
import FormulaUI
import FormulaUIApple
import CanvasCore
import MathKeyboard
import Testing

@MainActor
struct PlaneKeyboardParametricTemplateTests {
    @Test func completesPlanarTupleFromKeyboardAndArchivesBothComponents() async throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertNamedOperation(.parametric))
        plot.receiveKeyboardIntent(.insertSymbol("t"))
        #expect(!plot.commitWorkspaceDraft())
        #expect(plot.curveAuthoringMode == .explicit)
        #expect(plot.isEditingWorkspaceFormula)
        plot.receiveKeyboardIntent(.navigate(.down))
        plot.receiveKeyboardIntent(.insertSymbol("t"))
        for _ in 0..<180 {
            if plot.workspaceDraftCurve?.paths.isEmpty == false { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(plot.workspaceDraftCurve?.paths.isEmpty == false)
        #expect(plot.commitWorkspaceDraft())
        #expect(plot.curveAuthoringMode == .parametric)
        #expect(!plot.isEditingWorkspaceFormula)
        #expect(plot.committedNotation(for: .parametricX)?.content == [.symbol("t")])
        #expect(plot.committedNotation(for: .parametricY)?.content == [.symbol("t")])
        let notation = try #require(plot.committedWorkspaceDisplayNotation())
        guard case .template(let grouped)? = notation.content.first else {
            Issue.record("Committed preview must retain a vertically arranged parametric template")
            return
        }
        #expect(grouped.kind == .parametric(dimensions: 2))
        #expect(grouped.content(for: .component(0)) == [.symbol("t")])
        #expect(grouped.content(for: .component(1)) == [.symbol("t")])
        let layout = try #require(plot.committedWorkspaceDisplayLayout())
        #expect(layout.plan.fragments.contains { $0.kind == .groupDelimiter })
        #expect(plot.committedParametricRangeSuffix == ",  0 ≤ t ≤ 2π")
        plot.beginWorkspaceDraft()
        #expect(plot.host.currentEditingFormula.content == notation.content)
        #expect(plot.commitWorkspaceDraft())
        #expect(plot.committedNotation(for: .parametricY)?.content == [.symbol("t")])
        let archive = try workspace.makeArchive()
        let saved = try #require(archive.curves.first { $0.id == plot.workspaceObjectID })
        #expect(saved.mode == PlaneCurveAuthoringMode.parametric.rawValue)
        #expect(saved.formulas.count == 2)
        try await workspace.restoreArchive(archive)
        #expect(workspace.selectedPlot.committedWorkspaceDisplayNotation()?.content == notation.content)
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func commaMovesOutOfTupleAndAppliesClosedDomainWithoutChangingArchiveStructure() async throws {
        let workspace = try PlaneWorkspaceModel()
        workspace.add(.explicit)
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertNamedOperation(.parametric))
        plot.receiveKeyboardIntent(.insertSymbol("t"))
        plot.receiveKeyboardIntent(.navigate(.down))
        plot.receiveKeyboardIntent(.insertSymbol("t"))
        let comma = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: ",",
            charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43))
        #expect(plot.handleWorkspaceFormulaKey(comma))
        #expect(plot.host.currentEditingFormula.content.last == .operation(","))
        #expect(!plot.commitWorkspaceDraft())
        #expect(plot.curveAuthoringMode == .explicit)
        plot.receiveKeyboardIntent(.insertNumber("0"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThanOrEqual))
        plot.receiveKeyboardIntent(.insertSymbol("t"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThanOrEqual))
        plot.receiveKeyboardIntent(.insertNumber("2"))
        for _ in 0..<180 {
            if plot.workspaceDraftCurve?.paths.isEmpty == false { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(plot.workspaceDraftCurve?.paths.isEmpty == false)
        #expect(plot.commitWorkspaceDraft())
        #expect(plot.workspaceParameterDomain == (try SamplingDomain(lowerBound: 0, upperBound: 2)))
        let archive = try workspace.makeArchive()
        let record = try #require(archive.curves.first)
        #expect(record.parameterLower == 0 && record.parameterUpper == 2)
        #expect(record.formulas.count == 2)
        try await workspace.restoreArchive(archive)
        #expect(workspace.selectedPlot.committedParametricRangeSuffix == ",  0 ≤ t ≤ 2")
        await workspace.cancelSamplingForHostDeparture()
    }

    @Test func rejectsOpenAndInvalidRangesInsteadOfClampingThem() throws {
        let tuple = try FormulaTemplate(kind: .parametric(dimensions: 2), branches: [
            .init(.component(0), content: [.symbol("t")]),
            .init(.component(1), content: [.symbol("t")]),
        ])
        let prefix: [FormulaNode] = [.template(tuple), .operation(",")]
        let le: FormulaNode = .typedOperation(.lessThanOrEqual)
        let lt: FormulaNode = .typedOperation(.lessThan)
        let ge: FormulaNode = .typedOperation(.greaterThanOrEqual)
        let t: FormulaNode = .symbol("t")
        let zero: FormulaNode = .number("0")
        let two: FormulaNode = .number("2")
        #expect(throws: PlaneParametricTemplateInput.Failure.openRangeUnsupported) {
            try PlaneParametricTemplateInput(Formula(content: prefix + [zero, lt, t, le, two]))
        }
        for suffix: [FormulaNode] in [[two, le, t, le, zero], [zero, le, t], [zero, le, .symbol("x"), le, two]] {
            #expect(throws: PlaneParametricTemplateInput.Failure.invalidRange) {
                try PlaneParametricTemplateInput(Formula(content: prefix + suffix))
            }
        }
        let reversed = try PlaneParametricTemplateInput(Formula(content: prefix + [two, ge, t, ge, zero]))
        #expect(reversed.domain == (try SamplingDomain(lowerBound: 0, upperBound: 2)))
    }

}
