#if os(macOS)
import Foundation
import Formula
import MathKeyboard
import MathSemantics
import Testing
import UniformTypeIdentifiers
@testable import PlaneFeatureApple

@MainActor
struct PlaneWorkspaceRegionTests {
    @Test func canvasDefaultsFollowAppearanceWhileExplicitChoicesArePreserved() throws {
        let workspace = try PlaneWorkspaceModel()
        let light = workspace.resolvedCanvasBackground(isDark: false)
        let dark = workspace.resolvedCanvasBackground(isDark: true)
        #expect(workspace.canvasBackgroundPreset == .automatic)
        #expect(!PlaneWorkspaceModel.isDarkCanvas(light))
        #expect(PlaneWorkspaceModel.isDarkCanvas(dark))
        #expect(workspace.axesGridStyle(for: light).axisColor != workspace.axesGridStyle(for: dark).axisColor)

        workspace.selectCanvasBackgroundPreset(.paper)
        #expect(workspace.resolvedCanvasBackground(isDark: true) == workspace.resolvedCanvasBackground(isDark: false))
        workspace.selectCanvasBackgroundPreset(.automatic)
        #expect(workspace.resolvedCanvasBackground(isDark: true) == dark)
    }

    @Test func planeDocumentWritesAndReadsOnlyEmathica() async throws {
        #expect(PlaneWorkspaceFiles.defaultFilename == "Plane.emathica")
        #expect(PlaneWorkspaceFiles.documentType.identifier == "org.emathica.document")
        #expect(PlaneWorkspaceFiles.readableTypes == [PlaneWorkspaceFiles.documentType])

        let workspace = try PlaneWorkspaceModel()
        let plot = workspace.selectedPlot
        plot.beginWorkspaceDraft()
        plot.receiveKeyboardIntent(.insertSymbol("x"))
        plot.receiveKeyboardIntent(.insertComparison(.lessThan))
        plot.receiveKeyboardIntent(.insertNumber("1"))
        try #require(plot.commitWorkspaceDraft())
        let archive = try workspace.makeArchive()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let modern = directory.appendingPathComponent(PlaneWorkspaceFiles.defaultFilename)
        let legacy = directory.appendingPathComponent("Old.eMathica.json")
        try PlaneWorkspaceFiles.write(archive,to:modern)
        // Produce legacy bytes via the previous save implementation.
        try JSONEncoder().encode(archive).write(to:legacy,options:.atomic)

        let restored = try PlaneWorkspaceModel()
        try await restored.restoreArchive(PlaneWorkspaceFiles.read(from:modern))
        #expect(restored.objectRows.map(\.id) == [plot.workspaceObjectID])
        #expect(restored.objectRows.first?.isRegion == true)
        #expect(throws: PlaneWorkspaceFiles.FileError.invalidExtension) {
            _ = try PlaneWorkspaceFiles.read(from:legacy)
        }
        let invalidDestination = directory.appendingPathComponent("DoNotCreate.json")
        #expect(throws: PlaneWorkspaceFiles.FileError.invalidExtension) {
            try PlaneWorkspaceFiles.write(archive,to:invalidDestination)
        }
        #expect(!FileManager.default.fileExists(atPath:invalidDestination.path))
    }

    @Test func keyboardRealEmptyAndOriginPersistAsDistinctObjects() async throws {
        let workspace = try PlaneWorkspaceModel()
        func enter(_ plot: PlaneRealtimePlotModel, _ relation: FormulaComparisonOperator,
                   rightHandSide: [MathKeyboardIntent], yPower: Character = "2") {
            plot.beginWorkspaceDraft()
            for (name,power) in [("x",Character("2")),("y",yPower)] {
                if name == "y" { plot.receiveKeyboardIntent(.insertOperator(.add)) }
                plot.receiveKeyboardIntent(.insertSymbol(name))
                plot.receiveKeyboardIntent(.insertSuperscript)
                plot.receiveKeyboardIntent(.insertNumber(power))
                plot.handleFormulaArrow(.right,extending:false)
            }
            plot.receiveKeyboardIntent(.insertComparison(relation))
            for intent in rightHandSide { plot.receiveKeyboardIntent(intent) }
        }

        let empty = workspace.selectedPlot
        enter(empty,.lessThan,rightHandSide:[.insertOperator(.subtract),.insertNumber("1")])
        #expect(PlaneRealtimePlotModel.realDegeneracyLabel(empty.workspaceDraftRegion) == "空集 ∅")
        #expect(empty.commitWorkspaceDraft())
        #expect(PlaneRealtimePlotModel.realDegeneracyLabel(empty.workspaceRegion) == "空集 ∅")
        #expect(empty.activeSamplingTicket == nil)

        workspace.add(.explicit)
        let singleton = workspace.selectedPlot
        enter(singleton,.lessThanOrEqual,rightHandSide:[.insertNumber("0")])
        #expect(PlaneRealtimePlotModel.realDegeneracyLabel(singleton.workspaceDraftRegion) == "仅原点 (0, 0)")
        #expect(singleton.commitWorkspaceDraft())

        workspace.add(.explicit)
        let cubic = workspace.selectedPlot
        enter(cubic,.lessThan,rightHandSide:[.insertOperator(.subtract),.insertNumber("1")],yPower:"3")
        #expect(cubic.workspaceDraftRegion != nil)
        #expect(PlaneRealtimePlotModel.realDegeneracyLabel(cubic.workspaceDraftRegion) == nil)
        #expect(cubic.commitWorkspaceDraft())

        let archive = try workspace.makeArchive()
        let decoded = try JSONDecoder().decode(PlaneWorkspaceArchive.self,from:JSONEncoder().encode(archive))
        let restored = try PlaneWorkspaceModel()
        try await restored.restoreArchive(decoded)
        #expect(restored.objectRows.map(\.id) == [empty.workspaceObjectID,singleton.workspaceObjectID,cubic.workspaceObjectID])
        #expect(restored.objectRows.map { PlaneRealtimePlotModel.realDegeneracyLabel($0.plot.workspaceRegion) }
            == ["空集 ∅","仅原点 (0, 0)",nil])
        let allAreRegions = restored.objectRows.allSatisfy { $0.isRegion }
        #expect(allAreRegions)
    }

    @Test func planeCanvasToolbarOffersRealComplexAndModulusViews() {
        typealias Mode = PlaneCanvasDisplayMode
        func resolve(_ override: Mode?, complex: Bool, eligible: Bool, supported: Bool = true) -> Mode {
            Mode.resolved(override: override, selectedIsComplex: complex,
                          canShowComplexSurface: eligible, supportsComplexView: supported)
        }
        #expect(resolve(nil, complex: false, eligible: false) == .real)
        #expect(resolve(nil, complex: true, eligible: true) == .complexPlane)
        #expect(resolve(.complexModulus, complex: true, eligible: true) == .complexModulus)
        #expect(resolve(.complexModulus, complex: true, eligible: false) == .complexPlane)
        #expect(resolve(.complexPlane, complex: false, eligible: false) == .complexPlane)
        #expect(resolve(.real, complex: true, eligible: true) == .real)
        #expect(resolve(.complexModulus, complex: true, eligible: false, supported: false) == .real)

        var selected: Mode?
        let available = Mode.complexModulus.toolbarItem(
            current: .complexPlane, supportsComplexView: true, canShowComplexSurface: true
        ) { selected = $0 }
        #expect(available.isEnabled)
        #expect(available.label == "三维复模")
        available.action()
        #expect(selected == .complexModulus)
        let unavailable = Mode.complexModulus.toolbarItem(
            current: .real, supportsComplexView: true, canShowComplexSurface: false
        ) { _ in }
        #expect(!unavailable.isEnabled)
        #expect(unavailable.label.contains("选中"))
    }

    @Test func complexModulusKeyboardCommitArchiveAndEdit() async throws {
        let workspace = try PlaneWorkspaceModel()
        let disk = workspace.selectedPlot
        let id = disk.workspaceObjectID
        disk.beginWorkspaceDraft()
        disk.receiveKeyboardIntent(.insertNamedOperation(.absoluteValue))
        disk.receiveKeyboardIntent(.insertSymbol("z"))
        disk.handleFormulaArrow(.right,extending:false)
        disk.receiveKeyboardIntent(.insertComparison(.lessThan))
        disk.receiveKeyboardIntent(.insertNumber("1"))
        #expect(disk.workspaceDraftRegion?.isComplexMagnitude == true)
        #expect(disk.commitWorkspaceDraft())
        #expect(disk.workspaceRegion?.isComplexMagnitude == true)
        #expect(workspace.objectRows.map(\.id) == [id])
        #expect(disk.activeSamplingTicket == nil)
        #expect(workspace.addSlider(name:"z") == nil)
        let slider = try #require(workspace.addSlider(name:"a"))
        workspace.renameSlider("z",for:slider)
        #expect(workspace.sliders.first?.name == "a")

        workspace.add(.explicit)
        let square = workspace.selectedPlot
        square.beginWorkspaceDraft()
        square.receiveKeyboardIntent(.insertNamedOperation(.absoluteValue))
        square.receiveKeyboardIntent(.insertSymbol("z"))
        square.receiveKeyboardIntent(.insertSuperscript)
        square.receiveKeyboardIntent(.insertNumber("2"))
        square.handleFormulaArrow(.right,extending:false)
        square.receiveKeyboardIntent(.insertOperator(.add))
        square.receiveKeyboardIntent(.insertNumber("1"))
        square.handleFormulaArrow(.right,extending:false)
        square.receiveKeyboardIntent(.insertComparison(.lessThan))
        square.receiveKeyboardIntent(.insertNumber("0"))
        square.receiveKeyboardIntent(.insertOperator(.decimalPoint))
        square.receiveKeyboardIntent(.insertNumber("2"))
        #expect(square.workspaceDraftRegion?.isComplexMagnitude == true)
        let editorLayout = try #require(square.frame.formula)
        let editorGlyphs = editorLayout.plan.fragments.compactMap { $0.shapedRun?.text }
        #expect(editorGlyphs.filter { $0 == "|" }.count == 2)
        #expect(!editorGlyphs.contains { $0.contains("abs") })
        #expect(square.commitWorkspaceDraft())
        let rowLayout = try #require(square.committedLayout(for: .explicitFunction))
        let rowGlyphs = rowLayout.plan.fragments.compactMap { $0.shapedRun?.text }
        #expect(rowGlyphs.filter { $0 == "|" }.count == 2)
        #expect(!rowGlyphs.contains { $0.contains("abs") })

        let archive = try workspace.makeArchive()
        let decoded = try JSONDecoder().decode(PlaneWorkspaceArchive.self,from:JSONEncoder().encode(archive))
        let restored = try PlaneWorkspaceModel()
        try await restored.restoreArchive(decoded)
        #expect(restored.objectRows.map(\.id) == [id,square.workspaceObjectID])
        #expect(restored.objectRows.allSatisfy { $0.plot.workspaceRegion?.isComplexMagnitude == true })
        restored.select(id)
        let restoredDisk = restored.selectedPlot
        #expect(restoredDisk.isEditingWorkspaceFormula)
        for _ in 0..<12 { restoredDisk.handleFormulaArrow(.right,extending:false) }
        restoredDisk.receiveKeyboardIntent(.deleteBackward)
        restoredDisk.receiveKeyboardIntent(.insertNumber("0"))
        #expect(restoredDisk.workspaceDraftRegion?.isEmptyComplexMagnitude == true)
        #expect(restoredDisk.workspaceRegion?.isEmptyComplexMagnitude == false)
        #expect(restoredDisk.commitWorkspaceDraft())
        #expect(restoredDisk.workspaceRegion?.isEmptyComplexMagnitude == true)
        #expect(restored.objectRows.first?.id == id)
    }

    @Test func complexModulusRequiresExplicitBarsAndDistinguishesEmptyFromUnsupported() throws {
        let (scope,_) = try SymbolScope().addingDeclaration(named:"x")
        let z = FormulaNode.symbol("z")
        let body = [FormulaNode.superscript(base:[z],script:[.number("2")]),.typedOperation(.add),.number("1")]
        func bars(_ nodes: [FormulaNode]) throws -> FormulaNode {
            .template(try FormulaTemplate(kind:.application(.absoluteValue),
                branches:[.init(.argument,content:nodes)]))
        }
        func route(_ lhs: FormulaNode, _ comparison: FormulaOperator = .lessThan,
                   _ rhs: [FormulaNode], scope given: SymbolScope? = nil) throws -> PlaneRealtimePlotModel.RegionRoute {
            PlaneRealtimePlotModel.regionRoute(try Formula(content:[lhs,.typedOperation(comparison)]+rhs),in:given ?? scope)
        }
        if case .unsupported = try route(z,.lessThan,[.number("1")]) {} else { Issue.record("z was ordered without modulus") }
        if case .unsupportedComplex = try route(bars(body),.lessThan,[.number("1")]) {} else { Issue.record("q = 1 is not empty") }
        if case .supported(let negative) = try route(bars(body),.lessThan,[.typedOperation(.subtract),.number("1")]) {
            #expect(negative.isEmptyComplexMagnitude)
        } else { Issue.record("Negative q should be empty") }
        if case .supported(let zero) = try route(bars(body),.lessThanOrEqual,[.number("0")]) {
            #expect(!zero.isEmptyComplexMagnitude)
        } else { Issue.record("Inclusive zero has roots") }
        let (zSliderScope,_) = try scope.addingDeclaration(named:"z")
        if case .unsupported = try route(bars([z]),.lessThan,[.number("1")],scope:zSliderScope) {}
        else { Issue.record("Bound real z must not be reinterpreted") }
    }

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
    @Test func ordinaryKeyboardCommitsBothNewRegionKindsAndRestoresTheirNotation() async throws {
        let workspace=try PlaneWorkspaceModel()
        let strip=workspace.selectedPlot
        strip.beginWorkspaceDraft()
        for intent: MathKeyboardIntent in [.insertNumber("0"), .insertComparison(.lessThan), .insertSymbol("x"),
            .insertComparison(.lessThanOrEqual), .insertNumber("1")] { strip.receiveKeyboardIntent(intent) }
        #expect(strip.workspaceDraftRegion != nil)
        #expect(strip.commitWorkspaceDraft())
        workspace.add(.explicit)
        let curve=workspace.selectedPlot
        curve.beginWorkspaceDraft()
        curve.receiveKeyboardIntent(.insertSymbol("x"))
        curve.receiveKeyboardIntent(.insertSuperscript)
        curve.receiveKeyboardIntent(.insertNumber("2"))
        curve.handleFormulaArrow(.right,extending:false)
        curve.receiveKeyboardIntent(.insertOperator(.add))
        curve.receiveKeyboardIntent(.insertSymbol("y"))
        curve.receiveKeyboardIntent(.insertSuperscript)
        curve.receiveKeyboardIntent(.insertNumber("3"))
        curve.handleFormulaArrow(.right,extending:false)
        curve.receiveKeyboardIntent(.insertComparison(.lessThan))
        curve.receiveKeyboardIntent(.insertNumber("1"))
        #expect(curve.workspaceDraftRegion != nil)
        #expect(curve.commitWorkspaceDraft())
        #expect(workspace.objectRows.count == 2)
        let archive=try workspace.makeArchive()
        let decoded=try JSONDecoder().decode(PlaneWorkspaceArchive.self,from:JSONEncoder().encode(archive))
        let reopened=try PlaneWorkspaceModel()
        try await reopened.restoreArchive(decoded)
        #expect(reopened.objectRows.count == 2)
        #expect(reopened.objectRows.allSatisfy { $0.isRegion })
    }
}
#endif
