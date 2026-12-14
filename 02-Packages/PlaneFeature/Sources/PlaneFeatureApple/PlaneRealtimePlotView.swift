#if canImport(SwiftUI) && canImport(AppKit) && canImport(CoreText) && canImport(CoreGraphics)
import AppKit
import CanvasApple
import CanvasCore
import CoreGraphics
import CoreText
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import FunctionDefinitions
import MathSemantics
import NumericalComputation
import Sampling
import SwiftUI
import PlaneFeature
import PlaneRegionLab

public enum PlaneCurveAuthoringMode: String, CaseIterable, Identifiable, Sendable {
    case explicit
    case parametric
    case polar

    public var id: String { rawValue }
}

public enum PlaneCurveAuthoringComponent: String, CaseIterable, Identifiable, Sendable {
    case explicitFunction
    case parametricX
    case parametricY
    case polarRadius

    public var id: String { rawValue }

    fileprivate var mode: PlaneCurveAuthoringMode {
        switch self {
        case .explicitFunction: .explicit
        case .parametricX, .parametricY: .parametric
        case .polarRadius: .polar
        }
    }

    public var label: String {
        switch self {
        case .explicitFunction: "f(x)"
        case .parametricX: "x(t)"
        case .parametricY: "y(t)"
        case .polarRadius: "r(θ)"
        }
    }
}

enum PlaneSamplingRequestLifecycleEvent: Sendable {
    case coordinatorReturned(generation: UInt64, ticket: PlaneFunctionSamplingTicket)
    case discarded(generation: UInt64)
}

/// A narrow activity signal for an App host that arbitrates background compute.
public enum PlaneHostResourceActivity: Hashable, Sendable {
    case viewportGesture(isActive: Bool)
    case formulaSelection(isActive: Bool)
    case sampling(isActive: Bool)
    case authoringInput
}

/// A render transaction identity kept separate from Formula, FunctionDefinition, and Sampling bases.
public struct PlanePlotFrameIdentity: Hashable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
}

/// Formula render identity is separate from the containing Plane presentation frame.
public struct FormulaFrameIdentity: Hashable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
}

/// Tracks formula layout submission and the selected presentation milestone independently.
public struct FormulaFrameFreshness: Equatable, Sendable {
    public private(set) var desired: FormulaFrameIdentity?
    public private(set) var acceptedRenderInput: FormulaFrameIdentity?
    public private(set) var transactionCompleted: FormulaFrameIdentity?

    public init() {}

    public mutating func setDesired(_ identity: FormulaFrameIdentity) {
        desired = identity
    }

    @discardableResult
    public mutating func acceptRenderInput(_ identity: FormulaFrameIdentity) -> Bool {
        guard desired == identity else { return false }
        acceptedRenderInput = identity
        return true
    }

    @discardableResult
    public mutating func markTransactionCompleted(_ identity: FormulaFrameIdentity) -> Bool {
        guard desired == identity, acceptedRenderInput == identity else { return false }
        transactionCompleted = identity
        return true
    }
}

/// Tracks Plane frame submission separately from Formula's graph-coherence milestone.
public struct PlanePlotFrameFreshness: Equatable, Sendable {
    public private(set) var desired: PlanePlotFrameIdentity?
    public private(set) var acceptedRenderInput: PlanePlotFrameIdentity?
    public private(set) var lastTransactionCompleted: PlanePlotFrameIdentity?

    public init() {}

    public mutating func setDesired(_ identity: PlanePlotFrameIdentity) {
        desired = identity
    }

    @discardableResult
    public mutating func acceptRenderInput(_ identity: PlanePlotFrameIdentity) -> Bool {
        guard desired == identity else { return false }
        acceptedRenderInput = identity
        return true
    }

    /// A late draw callback cannot move the completed transaction backwards.
    @discardableResult
    public mutating func markTransactionCompleted(_ identity: PlanePlotFrameIdentity) -> Bool {
        guard desired == identity, acceptedRenderInput == identity else { return false }
        lastTransactionCompleted = identity
        return true
    }
}

/// A Plane result held until the latest Formula frame is presentation-ready.
public struct PendingPlaneGraphPresentation: Sendable {
    public let formulaBasis: FormulaBasis
    public let definitionBasis: FunctionDefinitionBasis
    public let samplingBasis: CurveSamplingContractBasis
    public let curve: CanvasProjectedCurve
}

/// Presentation-only coherence gate. It never accepts/rejects semantic definitions or sampling work.
public struct FormulaGraphPresentationBarrier: Sendable {
    public private(set) var latestFormulaBasis: FormulaBasis?
    public private(set) var latestFormulaFrameIdentity: FormulaFrameIdentity?
    public private(set) var completedFormulaFrameIdentity: FormulaFrameIdentity?
    public private(set) var acceptedDefinitionBasis: FunctionDefinitionBasis?
    public private(set) var definitionSourceFormulaBasis: FormulaBasis?
    public private(set) var acceptedSamplingBasis: CurveSamplingContractBasis?
    public private(set) var pendingPresentation: PendingPlaneGraphPresentation?

    public init() {}

    public mutating func beginFormulaFrame(basis: FormulaBasis, identity: FormulaFrameIdentity) {
        latestFormulaBasis = basis
        latestFormulaFrameIdentity = identity
        completedFormulaFrameIdentity = nil
        if pendingPresentation?.definitionBasis != acceptedDefinitionBasis {
            pendingPresentation = nil
        }
    }

    public mutating func acceptDefinition(formulaBasis: FormulaBasis, basis: FunctionDefinitionBasis) {
        definitionSourceFormulaBasis = formulaBasis
        acceptedDefinitionBasis = basis
        acceptedSamplingBasis = nil
        pendingPresentation = nil
    }

    public mutating func acceptSamplingBasis(_ basis: CurveSamplingContractBasis, for definition: FunctionDefinitionBasis) {
        guard acceptedDefinitionBasis == definition else { return }
        acceptedSamplingBasis = basis
        pendingPresentation = nil
    }

    @discardableResult
    public mutating func markFormulaTransactionCompleted(_ identity: FormulaFrameIdentity) -> PendingPlaneGraphPresentation? {
        guard latestFormulaFrameIdentity == identity else { return nil }
        completedFormulaFrameIdentity = identity
        guard let pendingPresentation, isCurrent(pendingPresentation) else {
            self.pendingPresentation = nil
            return nil
        }
        self.pendingPresentation = nil
        return pendingPresentation
    }

    /// Returns true only when this result belongs to the current definition/request and the
    /// latest Formula frame has reached its transaction-completed presentation milestone.
    @discardableResult
    public mutating func offer(_ candidate: PendingPlaneGraphPresentation) -> Bool {
        guard isCurrent(candidate) else { return false }
        guard latestFormulaFrameIdentity == completedFormulaFrameIdentity else {
            pendingPresentation = candidate
            return false
        }
        pendingPresentation = nil
        return true
    }

    public mutating func removeDefinition() {
        acceptedDefinitionBasis = nil
        definitionSourceFormulaBasis = nil
        acceptedSamplingBasis = nil
        pendingPresentation = nil
    }

    private func isCurrent(_ candidate: PendingPlaneGraphPresentation) -> Bool {
        candidate.definitionBasis == acceptedDefinitionBasis
            && candidate.formulaBasis == definitionSourceFormulaBasis
            && candidate.samplingBasis == acceptedSamplingBasis
    }
}

/// Immutable data installed by the model and consumed by the Apple render surface.
public struct PlaneRealtimePlotFrame: Sendable {
    public let identity: PlanePlotFrameIdentity
    public let formulaFrameIdentity: FormulaFrameIdentity
    public let formulaBasis: FormulaBasis
    public let viewConfigurationBasis: ViewConfigurationBasis
    public let formula: CoreTextFormulaLayout?
    public let formulaSelectionRects: [LayoutRect]
    public let formulaCaretRect: LayoutRect?
    public let curve: CanvasProjectedCurve
    public let axesGrid: CanvasAxesGridPresentation
    public let statusText: String
    public let formulaFrameCompletionDelayMilliseconds: UInt64
}

@MainActor
public final class PlaneRealtimePlotModel: ObservableObject {
    private static let defaultAxesGridPolicy = try! CanvasAxesGridPolicy(targetMajorSpacingPixels: 120)
    private var axesGridPolicy = PlaneRealtimePlotModel.defaultAxesGridPolicy
    @Published public private(set) var frame: PlaneRealtimePlotFrame
    @Published public private(set) var frameFreshness = PlanePlotFrameFreshness()
    @Published public private(set) var formulaFrameFreshness = FormulaFrameFreshness()
    @Published public private(set) var formulaBasis: FormulaBasis
    @Published public private(set) var viewConfiguration: PlaneViewportConfiguration
    @Published public private(set) var graphStatus: String = "sampling"
    @Published public private(set) var keyboardFeedback = "Ready"
    @Published public private(set) var slowEvaluatorEnabled = false
    @Published public private(set) var slowFormulaFrameEnabled = false
    @Published public private(set) var hasPendingGraphPresentation = false
    @Published public private(set) var timingSummary = "layout — · frame — · sampling —"
    @Published public private(set) var viewportSamplingTargets = 0
    @Published public private(set) var supersededViewportTargets = 0
    @Published public private(set) var curveAuthoringMode: PlaneCurveAuthoringMode = .explicit
    @Published public private(set) var activeAuthoringComponent: PlaneCurveAuthoringComponent = .explicitFunction
    @Published private(set) var parameterRangeLowerText = "0"
    @Published private(set) var parameterRangeUpperText = PlaneParameterRangeInput.text(for: 2 * .pi)
    @Published private(set) var authoringStatus = "Ready"
    @Published private(set) var parameterRangeError: String?

    public private(set) var host: PlaneFunctionDefinitionHost
    public var activeSamplingTicket: PlaneFunctionSamplingTicket? { currentTicket }
    public var canUndoFormulaEditing: Bool { host.canUndoEditing }
    public var canRedoFormulaEditing: Bool { host.canRedoEditing }
    public var graphShowsRetainedDefinition: Bool {
        guard formulaRetainsAcceptedDefinition,
              let accepted = activeSamplingDefinitionBasis,
              let shown = frame.curve.sourceBasis else { return false }
        switch frame.curve.status {
        case .current, .currentPartial: break
        default: return false
        }
        return shown.sourceIdentity == accepted.identity.rawValue
            && shown.sourceRevision == accepted.revision.rawValue
    }

    public let workspaceObjectID: UUID
    let usesWorkspaceDrafts: Bool
    @Published public private(set) var isEditingWorkspaceFormula = false
    @Published public private(set) var workspaceDraftCurve: CanvasProjectedCurve?
    @Published private(set) var workspaceDraftRegion: PlaneWorkspaceRegion?
    @Published private var committedPlaneRegion: PlaneWorkspaceRegion?
    @Published private var committedPiecewise: PlaneKeyboardPiecewiseCurve?
    var workspaceHasPiecewiseCurve: Bool { curveAuthoringMode == .explicit && committedPiecewise != nil }
    var workspaceRegion: PlaneWorkspaceRegion? { curveAuthoringMode == .explicit ? committedPlaneRegion : nil }
    static func realDegeneracyLabel(_ region: PlaneWorkspaceRegion?) -> String? {
        switch region?.realDegeneracy {
        case .empty: "空集 ∅"
        case .origin: "仅原点 (0, 0)"
        case .none: nil
        }
    }
    var keyboardDiagnostics: PlaneKeyboardDiagnostics?
    private var keyboardOrigin = "screen"
    private var workspaceDraftBase: PlaneFunctionDefinitionHost?
    private var workspaceDraftEditorBase: PlaneFunctionDefinitionHost?
    private var initialFormulaOverrides: [PlaneCurveAuthoringComponent: Formula] = [:]
    private var committedLayouts: [PlaneCurveAuthoringComponent: CoreTextFormulaLayout] = [:]
    private var parametricDisplayCache: (basis: [FormulaBasis], notation: Formula, layout: CoreTextFormulaLayout?)?
    private var workspaceDraftTask: Task<Void, Never>?
    private var workspaceDraftGeneration = UUID()
    private var workspaceDraftTaskGeneration: UUID?
    private var workspaceDraftSampling = false
    private var workspaceDraftReady = false
    private var commitWhenReady = false
    private var afterDeferredCommit: (() -> Void)?

    var hasQueuedWorkspaceDraftCommit: Bool { commitWhenReady }

    private let x: Symbol
    private let coordinator = PlaneLiveFunctionSamplingCoordinator()
    private let metrics: CoreTextFormulaLayoutMetrics
    private let layoutRequest = LayoutRequest(availableWidth: 760)
    private let renderer = CoreGraphicsFormulaRenderer()
    private var formulaInstallTime: TimeInterval?
    private var formulaLayoutMilliseconds: Double?
    private var formulaFrameMilliseconds: Double?
    private var semanticAcceptanceTime: TimeInterval?
    private var samplingMilliseconds: Double?
    private var renderInputTime: TimeInterval?
    private var currentTicket: PlaneFunctionSamplingTicket?
    private var activeSamplingDefinitionBasis: FunctionDefinitionBasis?
    private var formulaRetainsAcceptedDefinition = false
    private var viewportResamplingTask: Task<Void, Never>?
    private var isViewportGestureActive = false
    private var isZoomGestureActive = false
    private var lastGestureResampleTime: TimeInterval = 0
    private var pendingGestureResampling = false
    private var samplingRequestTask: Task<Void, Never>?
    private var samplingRequestGeneration: UInt64 = 0
    var samplingRequestLifecycleObserver: (@MainActor @Sendable (PlaneSamplingRequestLifecycleEvent) async -> Void)?
    fileprivate let resourceActivityObserver: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    private var samplingActivityIsActive = false
    private var frameCounter: UInt64 = 0
    private var formulaFrameCounter: UInt64 = 0
    private var currentFormulaFrameIdentity: FormulaFrameIdentity
    private var lastFormulaFrameBasis: FormulaBasis?
    private var formulaGraphBarrier = FormulaGraphPresentationBarrier()
    private let samplingDomainPolicy: PlaneSamplingDomainPolicy
    private var domain: SamplingDomain
    private var componentHosts: [PlaneCurveAuthoringComponent: PlaneFunctionDefinitionHost] = [:]
    private var authoringScopes: [PlaneCurveAuthoringMode: SymbolScope] = [:]
    private var baseAuthoringScopes: [PlaneCurveAuthoringMode: SymbolScope] = [:]
    private var sliderSymbolsByMode: [PlaneCurveAuthoringMode: [String: Symbol]] = [:]
    private var sliderBindingsByMode: [PlaneCurveAuthoringMode: [Symbol: Double]] = [:]
    private var sliderValuesByName: [String: Double] = [:]
    private var sliderRevision: UInt64 = 0
    private var isSliderResamplingInFlight = false
    private var hasPendingSliderResample = false
    private var hasPendingSliderResampleInteractive = false
    private var needsHighPrecisionSliderSettle = false
    var isSliderResamplingBusy: Bool { isSliderResamplingInFlight || hasPendingSliderResample }
    private var parameterSymbols: [PlaneCurveAuthoringMode: Symbol] = [:]
    private var parameterDomains: [PlaneCurveAuthoringMode: SamplingDomain] = [:]
    private var curveIdentities: [PlaneCurveAuthoringMode: FunctionDefinitionIdentity] = [:]
    private var curveRevisions: [PlaneCurveAuthoringMode: UInt64] = [:]
    private var explicitViewport: PlaneViewportConfiguration?
    private var latestSamplingState: PlaneFunctionSamplingState = .noDefinition
    private let quality = SamplingQuality.standard
    private let budget = SamplingBudget(maximumInitialSamples: 13, maximumSubdivisions: 768, maximumEvaluations: 2_048, maximumSubdivisionDepth: 12)
    private let interactiveBudget = SamplingBudget(maximumInitialSamples: 25, maximumSubdivisions: 256, maximumEvaluations: 768, maximumSubdivisionDepth: 10)
    private var viewport: CanvasCartesianViewport { viewConfiguration.viewport }

    /// Cancels Plane-owned work before its App host releases the foreground activity claim.
    public func cancelSamplingForHostDeparture() async {
        _ = advanceSamplingRequestGeneration()
        let departingRequest = samplingRequestTask
        let departingViewport = viewportResamplingTask
        samplingRequestTask?.cancel()
        samplingRequestTask = nil
        cancelViewportResamplingIfNeeded()
        invalidateWorkspacePreview()
        await workspaceDraftTask?.value
        await coordinator.cancelActiveSampling()
        await departingRequest?.value
        await departingViewport?.value
        setFormalSamplingActivity(false)
    }

    private func advanceSamplingRequestGeneration() -> UInt64 {
        let (nextGeneration, overflow) = samplingRequestGeneration.addingReportingOverflow(1)
        precondition(!overflow, "Plane sampling request generation exhausted")
        samplingRequestGeneration = nextGeneration
        return nextGeneration
    }

    @discardableResult
    private func beginSamplingRequestGeneration() -> UInt64 {
        let nextGeneration = advanceSamplingRequestGeneration()
        samplingRequestTask?.cancel()
        samplingRequestTask = nil
        cancelViewportResamplingIfNeeded()
        setFormalSamplingActivity(true)
        return nextGeneration
    }

    private func isLatestSamplingRequest(_ generation: UInt64) -> Bool {
        generation == samplingRequestGeneration
    }

    private func finishSamplingRequest(_ generation: UInt64) {
        guard isLatestSamplingRequest(generation) else { return }
        samplingRequestTask = nil
        setFormalSamplingActivity(false)
    }

    private func setFormalSamplingActivity(_ active: Bool) {
        let previous = samplingActivityIsActive || workspaceDraftSampling
        samplingActivityIsActive = active
        let next = samplingActivityIsActive || workspaceDraftSampling
        if previous != next { resourceActivityObserver?(.sampling(isActive: next)) }
    }

    private func setWorkspaceDraftSampling(_ active: Bool) {
        let previous = samplingActivityIsActive || workspaceDraftSampling
        workspaceDraftSampling = active
        let next = samplingActivityIsActive || workspaceDraftSampling
        if previous != next { resourceActivityObserver?(.sampling(isActive: next)) }
    }

    private func samplingViewport(for configuration: PlaneViewportConfiguration) -> SamplingViewport? {
        let viewport = configuration.viewport
        let isImplicit: Bool
        if case .implicit = samplingSource()?.input.definition {
            isImplicit = true
        } else {
            isImplicit = false
        }
        let xSpan = viewport.xRange.upperBound - viewport.xRange.lowerBound
        let ySpan = viewport.yRange.upperBound - viewport.yRange.lowerBound
        let padFactor = isImplicit ? 0.5 : 0.0
        let scale = 1.0 + 2.0 * padFactor
        guard let xRange = try? SamplingDomain(
            lowerBound: viewport.xRange.lowerBound - xSpan * padFactor,
            upperBound: viewport.xRange.upperBound + xSpan * padFactor
        ),
              let yRange = try? SamplingDomain(
                lowerBound: viewport.yRange.lowerBound - ySpan * padFactor,
                upperBound: viewport.yRange.upperBound + ySpan * padFactor
              ) else {
            return nil
        }
        return try? SamplingViewport(
            xRange: xRange,
            yRange: yRange,
            pixelWidth: viewport.size.width * scale,
            pixelHeight: viewport.size.height * scale
        )
    }

    private func requestedSamplingDomain(for configuration: PlaneViewportConfiguration) throws -> SamplingDomain {
        if curveAuthoringMode == .explicit {
            return try samplingDomainPolicy.domain(for: configuration.visibleXRange)
        }
        guard let parameterDomain = parameterDomains[curveAuthoringMode] else {
            throw SamplingRequestError.invalidDomain
        }
        return parameterDomain
    }

    private static func makeViewport() -> CanvasCartesianViewport {
        CanvasCartesianViewport(
            xRange: try! CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try! CanvasRange(lowerBound: -5, upperBound: 30),
            size: try! CanvasSize(width: 860, height: 360)
        )
    }

    public convenience init(
        resourceActivityObserver: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)? = nil
    ) throws {
        try self.init(workspaceID: nil, resourceActivityObserver: resourceActivityObserver)
    }

    init(
        workspaceID: UUID?,
        mode: PlaneCurveAuthoringMode = .explicit,
        configuration: PlaneViewportConfiguration? = nil,
        initialFormulas: [PlaneCurveAuthoringComponent: Formula] = [:],
        initialParameterDomain: SamplingDomain? = nil,
        initialSliders: [(name: String, value: Double)] = [],
        resourceActivityObserver: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    ) throws {
        self.resourceActivityObserver = resourceActivityObserver
        self.workspaceObjectID = workspaceID ?? UUID()
        self.usesWorkspaceDrafts = workspaceID != nil
        self.initialFormulaOverrides = initialFormulas
        for item in initialSliders {
            self.sliderValuesByName[item.name] = item.value
        }
        let (baseScope, declaration) = try SymbolScope().addingDeclaration(named: "x")
        x = try baseScope.symbol(for: declaration)
        let (explicitBaseScope, yDeclaration) = try baseScope.addingDeclaration(named: "y")
        let ySymbol = try explicitBaseScope.symbol(for: yDeclaration)
        var scope = explicitBaseScope
        var explicitSliderSymbols: [String: Symbol] = [:]
        var explicitBindings: [Symbol: Double] = [:]
        for item in initialSliders where item.name != "x" && item.name != "y" {
            if let (nextScope, decl) = try? scope.addingDeclaration(named: item.name),
               let sym = try? nextScope.symbol(for: decl) {
                scope = nextScope
                explicitSliderSymbols[item.name] = sym
                explicitBindings[sym] = item.value
            }
        }
        let request = LayoutRequest(availableWidth: 760)
        let initialViewport = configuration?.viewport ?? Self.makeViewport()
        let domainPolicy = try PlaneSamplingDomainPolicy(overscanFraction: 0.75)
        samplingDomainPolicy = domainPolicy
        domain = try domainPolicy.domain(for: initialViewport.xRange)
        let initialViewConfiguration = configuration ?? PlaneViewportConfiguration(viewport: initialViewport)
        explicitViewport = initialViewConfiguration
        viewConfiguration = initialViewConfiguration
        let font = try CoreTextFormulaFont.xitsMath(size: 19)
        metrics = CoreTextFormulaLayoutMetrics(font: font, revision: 1)
        let formula: Formula
        if let initialFormula = initialFormulas[.explicitFunction] {
            formula = try Self.linearizedComparison(initialFormula)
        } else {
            formula = try Formula(content: [])
        }
        let initialRegion:PlaneWorkspaceRegion?
        if case .supported(let value)=Self.regionRoute(formula,in:scope) { initialRegion=value }
        else { initialRegion=nil }
        committedPlaneRegion=initialRegion
        let initialPiecewise = Self.isPiecewiseFormula(formula)
            ? try PlaneKeyboardPiecewiseCurve(formula, scope: scope, parameter: x) : nil
        committedPiecewise = initialPiecewise
        let initialStatus = Self.realDegeneracyLabel(initialRegion) ??
            (initialRegion != nil ? "集合" : (formula.content.isEmpty ? "请先输入公式" : "sampling"))
        host = try PlaneFunctionDefinitionHost(
            projection: formula,
            scope: scope,
            parameter: x,
            secondaryParameter: ySymbol,
            domainCondition: nil,
            functionIdentity: FunctionDefinitionIdentity(rawValue: workspaceObjectID),
            sessionIdentity: AuthoringSessionIdentity(rawValue: workspaceObjectID.uuidString),
            objectIdentity: AuthoringObjectIdentity(rawValue: workspaceObjectID.uuidString),
            metrics: metrics,
            layoutRequest: request,
            externalSymbols: Set(explicitSliderSymbols.values.map(\.declarationIdentity)),
            initialRegionNotationOnly: initialRegion != nil || initialPiecewise != nil
        )
        componentHosts[.explicitFunction] = host
        baseAuthoringScopes[.explicit] = explicitBaseScope
        authoringScopes[.explicit] = scope
        sliderSymbolsByMode[.explicit] = explicitSliderSymbols
        sliderBindingsByMode[.explicit] = explicitBindings
        parameterSymbols[.explicit] = x
        parameterDomains[.explicit] = domain
        curveIdentities[.explicit] = host.functionIdentity
        curveRevisions[.explicit] = host.functionDefinitionBasis?.revision.rawValue ?? 0
        let defaultParameterDomain = try SamplingDomain(lowerBound: 0, upperBound: 2 * .pi)
        parameterDomains[.parametric] = initialParameterDomain ?? defaultParameterDomain
        parameterDomains[.polar] = initialParameterDomain ?? defaultParameterDomain
        formulaBasis = formula.basis
        formulaFrameCounter = 1
        let initialFormulaFrameIdentity = FormulaFrameIdentity(rawValue: formulaFrameCounter)
        currentFormulaFrameIdentity = initialFormulaFrameIdentity
        lastFormulaFrameBasis = formula.basis
        formulaGraphBarrier.beginFormulaFrame(basis: formula.basis, identity: initialFormulaFrameIdentity)
        if let initialDefinitionBasis = host.functionDefinitionBasis {
            formulaGraphBarrier.acceptDefinition(formulaBasis: formula.basis, basis: initialDefinitionBasis)
        }
        let initialFormula = try metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
        }
        let emptyPresentation = CanvasCurvePresentation(
            sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: initialViewport
        )
        frame = PlaneRealtimePlotFrame(
            identity: PlanePlotFrameIdentity(rawValue: 0),
            formulaFrameIdentity: initialFormulaFrameIdentity,
            formulaBasis: formula.basis,
            viewConfigurationBasis: initialViewConfiguration.basis,
            formula: initialFormula,
            formulaSelectionRects: [],
            formulaCaretRect: nil,
            curve: try CanvasCurveProjector.project(emptyPresentation),
            axesGrid: try CanvasAxesGridDeriver.derive(
                viewport: initialViewport,
                sourceBasis: CanvasViewConfigurationBasis(
                    viewIdentity: initialViewConfiguration.basis.viewIdentity.rawValue,
                    revision: initialViewConfiguration.basis.revision
                ),
                policy: Self.defaultAxesGridPolicy
            ),
            statusText: initialStatus,
            formulaFrameCompletionDelayMilliseconds: 0
        )
        frameCounter = 1
        let first = PlaneRealtimePlotFrame(
            identity: PlanePlotFrameIdentity(rawValue: frameCounter),
            formulaFrameIdentity: initialFormulaFrameIdentity,
            formulaBasis: formula.basis,
            viewConfigurationBasis: initialViewConfiguration.basis,
            formula: initialFormula,
            formulaSelectionRects: [],
            formulaCaretRect: nil,
            curve: try CanvasCurveProjector.project(emptyPresentation),
            axesGrid: try CanvasAxesGridDeriver.derive(
                viewport: initialViewport,
                sourceBasis: CanvasViewConfigurationBasis(
                    viewIdentity: initialViewConfiguration.basis.viewIdentity.rawValue,
                    revision: initialViewConfiguration.basis.revision
                ),
                policy: Self.defaultAxesGridPolicy
            ),
            statusText: initialStatus,
            formulaFrameCompletionDelayMilliseconds: 0
        )
        frame = first
        formulaFrameFreshness.setDesired(initialFormulaFrameIdentity)
        frameFreshness.setDesired(first.identity)
        graphStatus = initialStatus
        if mode != .explicit {
            selectCurveAuthoringMode(mode)
        } else if committedPiecewise != nil {
            rescheduleCurrentCurve()
        } else if initialRegion == nil,let initialDefinitionBasis = host.functionDefinitionBasis {
            activeSamplingDefinitionBasis = initialDefinitionBasis
            let requestGeneration = beginSamplingRequestGeneration()
            samplingRequestTask = Task { [weak self] in
                guard let self else { return }
                await self.scheduleCurrentCurve(
                    formulaBasis: formula.basis,
                    definitionBasis: initialDefinitionBasis,
                    requestGeneration: requestGeneration
                )
                self.finishSamplingRequest(requestGeneration)
            }
        }
    }

    func selectCurveAuthoringMode(_ mode: PlaneCurveAuthoringMode) {
        let component: PlaneCurveAuthoringComponent = switch mode {
        case .explicit: .explicitFunction
        case .parametric: .parametricX
        case .polar: .polarRadius
        }
        do {
            for candidate in Self.components(for: mode) {
                try ensureComponentHost(candidate)
            }
            let previousMode = curveAuthoringMode
            curveAuthoringMode = mode
            if previousMode != mode, !usesWorkspaceDrafts { updateViewportForAuthoringMode(from: previousMode, to: mode) }
            activateAuthoringComponent(
                component,
                refreshesParameterRangeDrafts: previousMode != mode
            )
        } catch {
            keyboardFeedback = "Could not prepare Formula input: \(error)"
        }
    }

    func selectCurveAuthoringComponent(_ component: PlaneCurveAuthoringComponent) {
        guard component != activeAuthoringComponent, component.mode == curveAuthoringMode else { return }
        let editing = isEditingWorkspaceFormula
        if editing, !commitWorkspaceDraft(queueIfSampling: true, afterCommit: { [weak self] in
            self?.selectCurveAuthoringComponent(component)
            self?.beginWorkspaceDraft(presentsWholeParametric: false)
        }) { return }
        do {
            try ensureComponentHost(component)
            activateAuthoringComponent(component, refreshesParameterRangeDrafts: false)
            if editing { beginWorkspaceDraft(presentsWholeParametric: false) }
        } catch {
            keyboardFeedback = "Could not prepare Formula input: \(error)"
        }
    }

    func updateParameterRangeDraft(lower: String? = nil, upper: String? = nil) {
        if let lower { parameterRangeLowerText = lower }
        if let upper { parameterRangeUpperText = upper }
    }

    func applyParameterRange() {
        guard curveAuthoringMode != .explicit else { return }
        switch PlaneParameterRangeInput.domain(lower: parameterRangeLowerText, upper: parameterRangeUpperText) {
        case .failure(let error):
            parameterRangeError = error.message
            authoringStatus = error.message
            return
        case .success(let requested):
            parameterRangeError = nil
            parameterDomains[curveAuthoringMode] = requested
            domain = requested
            parameterRangeLowerText = Self.rangeText(requested.lowerBound)
            parameterRangeUpperText = Self.rangeText(requested.upperBound)
            rescheduleCurrentCurve()
            if let base = workspaceDraftBase,
               host.currentEditingFormula.content != (workspaceDraftEditorBase ?? base).currentEditingFormula.content {
                scheduleWorkspacePreview()
            } else {
                authoringStatus = "Range updated"
            }
        }
    }

    private static func components(for mode: PlaneCurveAuthoringMode) -> [PlaneCurveAuthoringComponent] {
        switch mode {
        case .explicit: [.explicitFunction]
        case .parametric: [.parametricX, .parametricY]
        case .polar: [.polarRadius]
        }
    }

    private func ensureComponentHost(_ component: PlaneCurveAuthoringComponent) throws {
        guard componentHosts[component] == nil else { return }
        let mode = component.mode
        let scope: SymbolScope
        let parameter: Symbol
        if let existingScope = authoringScopes[mode], let existingParameter = parameterSymbols[mode] {
            scope = existingScope
            parameter = existingParameter
        } else {
            let symbolName = mode == .polar ? "θ" : "t"
            let (baseScope, declaration) = try SymbolScope().addingDeclaration(named: symbolName)
            parameter = try baseScope.symbol(for: declaration)
            baseAuthoringScopes[mode] = baseScope
            var enrichedScope = baseScope
            var modeSliderSymbols: [String: Symbol] = [:]
            var modeBindings: [Symbol: Double] = [:]
            for (sliderName, sliderValue) in sliderValuesByName where sliderName != symbolName {
                if let (nextScope, sliderDecl) = try? enrichedScope.addingDeclaration(named: sliderName),
                   let sliderSym = try? nextScope.symbol(for: sliderDecl) {
                    enrichedScope = nextScope
                    modeSliderSymbols[sliderName] = sliderSym
                    modeBindings[sliderSym] = sliderValue
                }
            }
            scope = enrichedScope
            authoringScopes[mode] = enrichedScope
            sliderSymbolsByMode[mode] = modeSliderSymbols
            sliderBindingsByMode[mode] = modeBindings
            parameterSymbols[mode] = parameter
        }

        let formula: Formula
        if let initialFormula = initialFormulaOverrides[component] {
            formula = initialFormula
        } else {
            formula = try Formula(content: [])
        }
        let identity = FunctionDefinitionIdentity(rawValue: UUID())
        let authoringID = "\(workspaceObjectID.uuidString)-\(component.rawValue)"
        var createdHost = try PlaneFunctionDefinitionHost(
            projection: formula,
            scope: scope,
            parameter: parameter,
            domainCondition: nil,
            functionIdentity: identity,
            sessionIdentity: AuthoringSessionIdentity(rawValue: authoringID),
            objectIdentity: AuthoringObjectIdentity(rawValue: authoringID),
            metrics: metrics,
            layoutRequest: layoutRequest
        )
        let externalIdentities = Set((sliderSymbolsByMode[mode] ?? [:]).values.map(\.declarationIdentity))
        if !externalIdentities.isEmpty {
            createdHost.updateScope(scope, externalSymbols: externalIdentities)
        }
        componentHosts[component] = createdHost
        if curveIdentities[mode] == nil {
            curveIdentities[mode] = FunctionDefinitionIdentity(rawValue: usesWorkspaceDrafts ? workspaceObjectID : UUID())
            curveRevisions[mode] = 0
        }
    }

    private func activateAuthoringComponent(
        _ component: PlaneCurveAuthoringComponent,
        refreshesParameterRangeDrafts: Bool
    ) {
        guard let nextHost = componentHosts[component] else { return }
        componentHosts[activeAuthoringComponent] = host
        let changedComponent = activeAuthoringComponent != component
        host = nextHost
        activeAuthoringComponent = component
        formulaBasis = host.currentEditingFormula.basis
        if let selectedDomain = parameterDomains[curveAuthoringMode] {
            if curveAuthoringMode != .explicit { domain = selectedDomain }
            if refreshesParameterRangeDrafts {
                parameterRangeLowerText = Self.rangeText(selectedDomain.lowerBound)
                parameterRangeUpperText = Self.rangeText(selectedDomain.upperBound)
                parameterRangeError = nil
            }
        }
        guard changedComponent else { return }
        if usesWorkspaceDrafts, activeSamplingDefinitionBasis == samplingSource()?.basis,
           activeSamplingDefinitionBasis != nil {
            installFrame(status: graphStatus)
            return
        }

        graphStatus = "sampling"
        installFrame(status: graphStatus)
        rescheduleCurrentCurve()
    }

    private func updateViewportForAuthoringMode(
        from previousMode: PlaneCurveAuthoringMode,
        to nextMode: PlaneCurveAuthoringMode
    ) {
        if previousMode == .explicit, nextMode != .explicit {
            explicitViewport = viewConfiguration
            guard let curveYRange = try? CanvasRange(lowerBound: -6, upperBound: 4) else { return }
            let curveViewport = CanvasCartesianViewport(
                xRange: viewConfiguration.viewport.xRange,
                yRange: curveYRange,
                size: viewConfiguration.viewport.size
            )
            if let next = configurationWithNewRevision(using: curveViewport) {
                viewConfiguration = next
            }
        } else if previousMode != .explicit, nextMode == .explicit,
                  let saved = explicitViewport?.viewport {
            let restoredViewport = CanvasCartesianViewport(
                xRange: saved.xRange,
                yRange: saved.yRange,
                size: saved.size
            )
            if let next = configurationWithNewRevision(using: restoredViewport) {
                viewConfiguration = next
                explicitViewport = next
            }
        }
    }

    private func configurationWithNewRevision(using viewport: CanvasCartesianViewport) -> PlaneViewportConfiguration? {
        let (revision, overflow) = viewConfiguration.basis.revision.addingReportingOverflow(1)
        guard !overflow else { return nil }
        return PlaneViewportConfiguration(
            viewIdentity: viewConfiguration.basis.viewIdentity,
            revision: revision,
            viewport: viewport
        )
    }

    private static func rangeText(_ value: Double) -> String {
        PlaneParameterRangeInput.text(for: value)
    }

    private func cacheActiveHost() {
        componentHosts[activeAuthoringComponent] =
            workspaceDraftEditorBase != nil ? (workspaceDraftBase ?? host) : host
    }

    private func samplingSource() -> (input: PlaneFunctionDownstreamInput, basis: FunctionDefinitionBasis)? {
        guard workspaceRegion == nil, !workspaceHasPiecewiseCurve else { return nil }
        return samplingSource(overridingActiveHost: workspaceDraftEditorBase != nil ? (workspaceDraftBase ?? host) : host)
    }

    private func samplingSource(
        overridingActiveHost activeHost: PlaneFunctionDefinitionHost
    ) -> (input: PlaneFunctionDownstreamInput, basis: FunctionDefinitionBasis)? {
        func componentHost(_ component: PlaneCurveAuthoringComponent) -> PlaneFunctionDefinitionHost? {
            component == activeAuthoringComponent ? activeHost : componentHosts[component]
        }
        switch curveAuthoringMode {
        case .explicit:
            guard activeAuthoringComponent == .explicitFunction,
                  let input = activeHost.downstreamInput,
                  let basis = activeHost.functionDefinitionBasis else { return nil }
            return (input, basis)

        case .parametric:
            guard let xInput = componentHost(.parametricX)?.downstreamInput,
                  let yInput = componentHost(.parametricY)?.downstreamInput,
                  let parameter = parameterSymbols[.parametric],
                  let identity = curveIdentities[.parametric] else { return nil }
            let definition = CurveSamplingDefinition.parametric(x: xInput.output, y: yInput.output)
            let revision = curveRevisions[.parametric] ?? 0
            let input = PlaneFunctionDownstreamInput(
                functionIdentity: identity,
                definition: definition,
                parameter: parameter,
                domainCondition: Self.combinedCondition(xInput.domainCondition, yInput.domainCondition),
                sourceRevision: revision
            )
            return (input, input.definitionBasis)

        case .polar:
            guard let input = componentHost(.polarRadius)?.downstreamInput,
                  let parameter = parameterSymbols[.polar],
                  let identity = curveIdentities[.polar] else { return nil }
            let revision = curveRevisions[.polar] ?? 0
            let curveInput = PlaneFunctionDownstreamInput(
                functionIdentity: identity,
                definition: .polar(radius: input.output),
                parameter: parameter,
                domainCondition: input.domainCondition,
                sourceRevision: revision
            )
            return (curveInput, curveInput.definitionBasis)
        }
    }

    private static func combinedCondition(_ first: Condition?, _ second: Condition?) -> Condition? {
        switch (first, second) {
        case (nil, nil): nil
        case (let condition?, nil), (nil, let condition?): condition
        case (let first?, let second?) where first == second: first
        case (let first?, let second?): .allOf([first, second])
        }
    }


    private func rescheduleCurrentCurve() {
        cacheActiveHost()
        let requestGeneration = beginSamplingRequestGeneration()
        if workspaceHasPiecewiseCurve, let piecewise = committedPiecewise {
            scheduleCommittedPiecewise(piecewise, requestGeneration: requestGeneration)
            return
        }
        guard let source = samplingSource() else {
            formulaRetainsAcceptedDefinition = false
            graphStatus = Self.realDegeneracyLabel(workspaceRegion) ?? (workspaceRegion == nil ? "incomplete curve definition" : "集合")
            currentTicket = nil
            formulaGraphBarrier.removeDefinition()
            installFrame(curve: try? CanvasCurveProjector.project(CanvasCurvePresentation(
                sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: viewConfiguration.viewport
            )), status: graphStatus)
            let oldBasis = activeSamplingDefinitionBasis
            activeSamplingDefinitionBasis = nil
            if let oldBasis {
                samplingRequestTask = Task { [weak self] in
                    guard let self else { return }
                    defer { self.finishSamplingRequest(requestGeneration) }
                    guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
                    do {
                        try await self.coordinator.removeFunction(basedOn: oldBasis)
                    } catch {
                        return
                    }
                    guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
                }
            }
            if oldBasis == nil { finishSamplingRequest(requestGeneration) }
            authoringStatus = Self.realDegeneracyLabel(workspaceRegion) ?? (workspaceRegion == nil ? "Complete every curve component to sample" : "集合已确认")
            return
        }
        let sourceFormulaBasis = host.currentEditingFormula.basis
        formulaRetainsAcceptedDefinition = false
        activeSamplingDefinitionBasis = source.basis
        currentTicket = nil
        formulaGraphBarrier.acceptDefinition(formulaBasis: sourceFormulaBasis, basis: source.basis)
        graphStatus = "sampling"
        authoringStatus = "Ready"
        installResamplingFallback(target: source.basis)
        samplingRequestTask = Task { [weak self] in
            guard let self else { return }
            await self.scheduleCurrentCurve(
                formulaBasis: sourceFormulaBasis,
                definitionBasis: source.basis,
                requestGeneration: requestGeneration
            )
            self.finishSamplingRequest(requestGeneration)
        }
    }

    /// Applies Formula, installs its layout, and attempts semantic acceptance without waiting for render.
    public func send(_ event: FormulaAuthoringInputEvent) {
        guard !usesWorkspaceDrafts || isEditingWorkspaceFormula else { return }
        do {
            let result = try host.handle(event)
            switch result {
            case .preview(let text):
                authoringStatus = "Typing: \(text)"
                if isEditingWorkspaceFormula, Self.isPiecewiseFormula(host.currentEditingFormula) {
                    scheduleWorkspacePreview()
                }
                return
            case .compositionPreview(let text):
                authoringStatus = "Composing: \(text)"
                return
            case .runCleared:
                authoringStatus = "Ready"
                if isEditingWorkspaceFormula, Self.isPiecewiseFormula(host.currentEditingFormula) {
                    scheduleWorkspacePreview()
                }
                return
            case .compositionCleared:
                authoringStatus = "Ready"
                return
            case .proposal:
                authoringStatus = "Ready"
            case .selectionChanged, .noChange, .unhandled, .backpressured, .sessionClosed:
                break
            }
            guard case .proposal(let proposal, let retryAfterAcceptance) = result else { return }
            let editStart = ProcessInfo.processInfo.systemUptime
            switch host.applyEditingProposal(proposal) {
            case .applied(let formula, _, _):
                resourceActivityObserver?(.authoringInput)
                formulaBasis = formula.basis
                formulaInstallTime = editStart
                installFrame(status: graphStatus)
                formulaLayoutMilliseconds = (ProcessInfo.processInfo.systemUptime - editStart) * 1_000
                updateTimingSummary()
                if usesWorkspaceDrafts {
                    commitWhenReady = false
                    afterDeferredCommit = nil
                    scheduleWorkspacePreview()
                } else {
                    resolveFormulaImmediately(basis: formula.basis)
                }
                if let retryAfterAcceptance { send(retryAfterAcceptance) }
            case .rejected, .stale, .ignored:
                break
            }
        } catch {
            graphStatus = "input failure"
            authoringStatus = "Formula input failed"
        }
    }

    private func keyboardSnapshot()->PlaneKeyboardDiagnostics.Snapshot? {
        guard keyboardDiagnostics?.enabled==true else { return nil }
        let formula=host.currentEditingFormula
        let shape:String
        if formula.content.count==1,case .condition(.comparison(let relation,let lhs,let rhs))=formula.content[0] {
            shape="comparison.\(relation):lhs=\(lhs.count),rhs=\(rhs.count)"
        } else if formula.content.count==1,case .condition(.allOf(let conditions))=formula.content[0] {
            shape="condition.allOf:\(conditions.count)"
        } else if let i = formula.content.firstIndex(where: {
            if case .typedOperation(let op) = $0 { return op.comparison != nil }
            return false
        }), case .typedOperation(let op) = formula.content[i] {
            shape = "linear.\(op):lhs=\(i),rhs=\(formula.content.count - i - 1)"
        } else { shape=formula.content.isEmpty ? "empty":"formula.nodes=\(formula.content.count)" }
        let address=host.selection.caretPosition?.address
        let caret=address.map { "\($0.path):\($0.location)" } ?? "range"
        let state=workspaceDraftRegion != nil ? "region-preview" : (workspaceRegion != nil ? "region" :
            (host.functionDefinitionBasis != nil ? "curve" : "none"))
        return .init(notation:String(formula.toLaTeX().prefix(600)),topLevel:shape,
                     caret:String(caret.prefix(200)),state:state,authoring:String(authoringStatus.prefix(180)))
    }

    public func receiveKeyboardIntent(_ intent: MathKeyboardIntent) {
        let before=keyboardSnapshot()
        defer {
            if let before,let after=keyboardSnapshot() {
                keyboardDiagnostics?.append(row:workspaceObjectID,phase:"intent."+keyboardOrigin,action:String(String(describing:intent).prefix(160)),
                                            before:before,after:after)
            }
        }
        // Plane compares two written expressions in one editable row. Structured
        // comparison templates remain available to other authoring hosts.
        if usesWorkspaceDrafts,
           curveAuthoringMode == .explicit || PlaneParametricTemplateInput.recognizes(host.currentEditingFormula),
           case .insertComparison(let relation) = intent {
            send(.explicitVirtualKey(.insertTypedOperation(relation.notationOperator)))
            return
        }
        switch MathKeyboardFormulaUIAdapter.route(intent, selection: host.selection) {
        case .formula(let event):
            send(event)
            if case .typedGrapheme = event {
                send(.boundary(.explicitCommit))
            }
        case .verticalNavigation(let direction):
            do {
                if host.hasActiveTypedRun { send(.boundary(.tap)) }
                if try host.moveVertically(direction) {
                    keyboardFeedback = "Ready"
                    installFrame(status: graphStatus)
                } else {
                    keyboardFeedback = "No vertical structural target"
                }
            } catch {
                keyboardFeedback = "Vertical navigation failed"
            }
        case .host(.confirm):
            if usesWorkspaceDrafts { _ = commitWorkspaceDraft(queueIfSampling: true) }
            else { send(.boundary(.enter)) }
        case .host(.undo): restoreFormulaHistory(undo: true)
        case .host(.redo): restoreFormulaHistory(undo: false)
        case .keyboardState:
            break
        case .unavailable(let reason):
            keyboardFeedback = "Unavailable: \(reason)"
        }
        if case .insertNumber = intent {
            send(.boundary(.explicitCommit))
        }
    }

    public func updateFormulaSelection(at point: CanvasPoint, in viewSize: CGSize, extending: Bool) {
        let before = keyboardSnapshot()
        defer { recordKeyboardNavigation("click", before: before) }
        guard let plan = host.currentLayoutPlan else { return }
        let formula = host.currentEditingFormula
        guard let transform = FormulaPreviewCoordinateTransform(planBounds: plan.bounds, viewSize: viewSize),
              let planPoint = transform.layoutPoint(from: CGPoint(x: point.x, y: point.y)) else { return }
        guard let position = try? plan.hitTest(
            planPoint, formula: formula, metrics: metrics, request: layoutRequest
        ) else { return }
        if extending, let anchor = host.selection.rangeEndpoints?.anchor ?? host.selection.caretPosition {
            installFormulaSelection(.range(FormulaSelection(anchor: anchor, focus: position)))
        } else {
            installFormulaSelection(.caret(position))
        }
    }

    /// Handles native arrow keys from the focused Formula preview. Shift extends the existing
    /// Formula selection; positions are resolved by FormulaUI's structural/layout navigation.
    func handleFormulaArrow(_ direction: FormulaPreviewArrow, extending: Bool) {
        let before = keyboardSnapshot()
        defer { recordKeyboardNavigation("arrow.\(direction)", before: before) }
        if host.hasActiveTypedRun { send(.boundary(.tap)) }

        let anchor: FormulaPosition
        let focus: FormulaPosition
        switch host.selection {
        case .caret(let position):
            anchor = position
            focus = position
        case .range(let selection):
            anchor = selection.anchor
            focus = selection.focus
        }

        if extending {
            let destination: FormulaPosition?
            switch direction {
            case .left:
                destination = try? host.currentEditingFormula.logicalNeighbor(of: focus, direction: .left)
            case .right:
                destination = try? host.currentEditingFormula.logicalNeighbor(of: focus, direction: .right)
            case .up, .down:
                destination = verticalFormulaDestination(from: focus, direction: direction == .up ? .up : .down)
            }
            guard let destination else { return }
            installFormulaSelection(.range(FormulaSelection(anchor: anchor, focus: destination)))
            return
        }

        switch direction {
        case .left, .right:
            do {
                _ = try host.handle(.moveHorizontal(direction == .left ? .left : .right))
                installFrame(status: graphStatus)
            } catch {
                keyboardFeedback = "Horizontal navigation failed"
            }
        case .up, .down:
            if case .range = host.selection {
                installFormulaSelection(.caret(focus))
            }
            do {
                if try host.moveVertically(direction == .up ? .up : .down) {
                    installFrame(status: graphStatus)
                }
            } catch {
                keyboardFeedback = "Vertical navigation failed"
            }
        }
    }

    private func recordKeyboardNavigation(_ action: String, before: PlaneKeyboardDiagnostics.Snapshot?) {
        guard let before, let after = keyboardSnapshot(), before.caret != after.caret else { return }
        keyboardDiagnostics?.append(row: workspaceObjectID, phase: "selection", action: action,
                                    before: before, after: after)
    }

    private func verticalFormulaDestination(
        from position: FormulaPosition,
        direction: FormulaVerticalDirection
    ) -> FormulaPosition? {
        try? host.verticalDestination(from: position, direction: direction)
    }

    private func installFormulaSelection(_ selection: AuthoringSelectionState) {
        do {
            _ = try host.handle(.selectionChange(selection))
            resourceActivityObserver?(.authoringInput)
            installFrame(status: graphStatus)
        } catch {
            keyboardFeedback = "Selection update failed"
        }
    }

    func restoreFormulaHistory(undo: Bool) {
        if let base = workspaceDraftBase {
            guard host.moveWorkspaceEditingHistory(undo: undo, from: workspaceDraftEditorBase ?? base) else { return }
            formulaBasis = host.currentEditingFormula.basis
            commitWhenReady = false
            afterDeferredCommit = nil
            installFrame(status: graphStatus)
            scheduleWorkspacePreview()
            return
        }
        let previousDefinition = host.functionDefinitionBasis
        let changed = undo ? host.undoEditing() : host.redoEditing()
        guard changed else {
            keyboardFeedback = undo ? "Nothing to undo" : "Nothing to redo"
            return
        }
        let formula = host.currentEditingFormula
        formulaBasis = formula.basis
        cacheActiveHost()
        keyboardFeedback = undo ? "Undone" : "Redone"
        if curveAuthoringMode == .explicit, committedPiecewise != nil || Self.isPiecewiseFormula(formula) {
            committedPiecewise = try? PlaneKeyboardPiecewiseCurve(formula, scope: host.scope, parameter: x)
            rescheduleCurrentCurve()
            return
        }
        if let definitionBasis = host.functionDefinitionBasis {
            if previousDefinition != definitionBasis {
                if curveAuthoringMode != .explicit {
                    curveRevisions[curveAuthoringMode, default: 0] &+= 1
                }
                graphStatus = "sampling"
                rescheduleCurrentCurve()
            } else {
                graphStatus = "current"
                installFrame(status: graphStatus)
            }
        } else {
            graphStatus = "incomplete curve definition"
            rescheduleCurrentCurve()
            if previousDefinition == nil { installFrame(status: graphStatus) }
        }
    }

    public func undoWorkspaceFormula() {
        restoreFormulaHistory(undo: true)
    }

    public func redoWorkspaceFormula() {
        restoreFormulaHistory(undo: false)
    }

    public func markPlaneFrameTransactionCompleted(_ identity: PlanePlotFrameIdentity) {
        guard !usesWorkspaceDrafts else { return }
        guard frameFreshness.markTransactionCompleted(identity) else { return }
        if let renderInputTime {
            formulaFrameMilliseconds = (ProcessInfo.processInfo.systemUptime - renderInputTime) * 1_000
            self.renderInputTime = nil
            updateTimingSummary()
        }
    }

    public func acceptFormulaRenderInput(_ identity: FormulaFrameIdentity) -> Bool {
        if usesWorkspaceDrafts { return frame.formulaFrameIdentity == identity }
        return formulaFrameFreshness.acceptRenderInput(identity)
    }

    public func markFormulaFrameTransactionCompleted(_ identity: FormulaFrameIdentity) {
        guard !usesWorkspaceDrafts else { return }
        guard formulaFrameFreshness.markTransactionCompleted(identity) else { return }
        guard let pending = formulaGraphBarrier.markFormulaTransactionCompleted(identity) else { return }
        hasPendingGraphPresentation = false
        graphStatus = Self.label(for: pending.curve.status)
        installFrame(curve: pending.curve, status: graphStatus)
    }

    public func setSlowFormulaFrameEnabled(_ enabled: Bool) {
        slowFormulaFrameEnabled = enabled
    }

    public func setViewportGestureActive(_ isActive: Bool) {
        guard isViewportGestureActive != isActive else { return }
        isViewportGestureActive = isActive
        if !isActive {
            isZoomGestureActive = false
            if pendingGestureResampling {
                pendingGestureResampling = false
                if samplingSource() != nil {
                    scheduleViewportResampling(viewConfiguration)
                }
            } else if frame.curve.viewport != viewConfiguration.viewport {
                installFrame(status: graphStatus)
            }
        }
    }

    /// Applies a content-following mouse/trackpad drag in viewport-relative screen points.
    public func panViewport(byScreenDelta delta: CanvasPoint) {
        guard let next = try? viewConfiguration.panned(byScreenDelta: delta) else { return }
        installViewConfiguration(next)
    }

    /// Zooms around a viewport-relative screen anchor without moving that anchor's math point.
    public func zoomViewport(by scale: Double, aroundScreenPoint anchor: CanvasPoint) {
        if isViewportGestureActive { isZoomGestureActive = true }
        guard let next = try? viewConfiguration.zoomed(by: scale, aroundScreenPoint: anchor) else { return }
        installViewConfiguration(next)
    }

    public func applyViewportIntent(_ intent: PlaneViewportIntent) {
        switch intent {
        case .pan(_, let delta):
            panViewport(byScreenDelta: delta)
        case .zoom(_, let scale, let anchor):
            let resolvedAnchor = anchor ?? CanvasPoint(
                x: viewConfiguration.viewport.size.width / 2,
                y: viewConfiguration.viewport.size.height / 2
            )
            zoomViewport(by: scale, aroundScreenPoint: resolvedAnchor)
        }
    }

    /// Tracks a logical-size change as view presentation state; no mathematical source changes.
    public func resizeViewport(to size: CanvasSize) {
        guard size != viewConfiguration.viewport.size else { return }
        guard let next = try? viewConfiguration.resized(to: size) else { return }
        installViewConfiguration(next)
    }

    func installViewConfiguration(_ configuration: PlaneViewportConfiguration) {
        guard configuration.basis.viewIdentity == viewConfiguration.basis.viewIdentity,
              configuration.basis.revision > viewConfiguration.basis.revision else { return }
        viewConfiguration = configuration
        if isEditingWorkspaceFormula { scheduleWorkspacePreview() }
        if curveAuthoringMode == .explicit { explicitViewport = configuration }
        if workspaceHasPiecewiseCurve {
            installFrame(status: graphStatus)
            rescheduleCurrentCurve()
            return
        }
        guard let source = samplingSource() else {
            let generation = beginSamplingRequestGeneration()
            finishSamplingRequest(generation)
            currentTicket = nil
            let empty = CanvasCurvePresentation(
                sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: configuration.viewport
            )
            guard let projected = try? CanvasCurveProjector.project(empty) else { return }
            graphStatus = Self.realDegeneracyLabel(workspaceRegion) ?? (workspaceRegion == nil ? "noGraph" : "集合")
            installFrame(curve: projected, status: graphStatus)
            return
        }
        let definitionBasis = source.basis
        let coveredDomain = Self.requestDomain(in: latestSamplingState)
        let isImplicit: Bool
        if case .implicit = source.input.definition {
            isImplicit = true
        } else {
            isImplicit = false
        }
        let targetViewport = samplingViewport(for: configuration)
        let hasImplicitYCoverage: Bool = {
            guard isImplicit,
                  let cachedViewport = currentTicket?.request.viewport,
                  let targetViewport else { return false }
            let cachedXSpan = cachedViewport.xRange.upperBound - cachedViewport.xRange.lowerBound
            let targetXSpan = targetViewport.xRange.upperBound - targetViewport.xRange.lowerBound
            let cachedYSpan = cachedViewport.yRange.upperBound - cachedViewport.yRange.lowerBound
            let targetYSpan = targetViewport.yRange.upperBound - targetViewport.yRange.lowerBound
            // Resample whenever the user zooms in significantly (>15% smaller math span)
            // so coarse zoomed-out samples are never stretched across zoomed-in views.
            guard targetXSpan >= cachedXSpan * 0.85,
                  targetYSpan >= cachedYSpan * 0.85 else {
                return false
            }
            return cachedViewport.yRange.lowerBound <= configuration.viewport.yRange.lowerBound
                && cachedViewport.yRange.upperBound >= configuration.viewport.yRange.upperBound
        }()
        let hasCoverage = curveAuthoringMode != .explicit
            || (coveredDomain.map { samplingDomainPolicy.covers(configuration.visibleXRange, with: $0) } ?? false)
        let viewportMatches: Bool
        if isImplicit {
            viewportMatches = hasImplicitYCoverage && currentTicket?.request.viewport != nil
        } else {
            viewportMatches = currentTicket?.request.viewport == targetViewport
        }
        guard hasCoverage, viewportMatches else {
            let targetDomain: SamplingDomain? = hasCoverage
                ? (currentTicket?.request.domain ?? domain)
                : (try? requestedSamplingDomain(for: configuration))
            // Revoke the prior camera basis even when the old domain still covers the new view.
            currentTicket = nil
            if isViewportGestureActive {
                pendingGestureResampling = true
                // Immediately update axes/grid and keep existing curve scaled via CGContext at 60fps.
                installFrame(status: graphStatus)
                // Only throttle-resample pans; zoom gestures stay pure 60fps affine until gesture ends.
                if !isZoomGestureActive {
                    let now = ProcessInfo.processInfo.systemUptime
                    if viewportResamplingTask == nil, now - lastGestureResampleTime >= 0.12 {
                        lastGestureResampleTime = now
                        scheduleViewportResampling(configuration)
                    }
                }
            } else {
                if let targetDomain { installViewportResamplingFallback(targetDomain, definitionBasis: definitionBasis) }
                pendingGestureResampling = false
                scheduleViewportResampling(configuration)
            }
            return
        }
        cancelViewportResamplingIfNeeded()
        installSamplingState(latestSamplingState)
    }

    private func scheduleViewportResampling(_ configuration: PlaneViewportConfiguration) {
        cancelViewportResamplingIfNeeded()
        let requestGeneration = beginSamplingRequestGeneration()
        viewportSamplingTargets += 1
        viewportResamplingTask = Task { [weak self] in
            guard let self else { return }
            defer { self.finishSamplingRequest(requestGeneration) }
            guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
            await self.resampleForCurrentDefinition(configuration, requestGeneration: requestGeneration)
            guard self.isLatestSamplingRequest(requestGeneration),
                  self.viewConfiguration.basis == configuration.basis else { return }
            self.viewportResamplingTask = nil
        }
    }

    private func cancelViewportResamplingIfNeeded() {
        isSliderResamplingInFlight = false
        hasPendingSliderResample = false
        guard let viewportResamplingTask else { return }
        viewportResamplingTask.cancel()
        self.viewportResamplingTask = nil
        supersededViewportTargets += 1
    }

    private func installViewportResamplingFallback(
        _ targetDomain: SamplingDomain,
        definitionBasis: FunctionDefinitionBasis
    ) {
        let target = CanvasCurveBasis(
            sourceIdentity: definitionBasis.identity.rawValue,
            sourceRevision: definitionBasis.revision.rawValue,
            samplingDomain: try? CanvasRange(lowerBound: targetDomain.lowerBound, upperBound: targetDomain.upperBound),
            quality: quality.rawValue,
            maximumEvaluations: budget.maximumEvaluations,
            maximumSubdivisions: budget.maximumSubdivisions,
            maximumSubdivisionDepth: budget.maximumSubdivisionDepth
        )
        guard let presentation = try? PlaneCanvasPresentationProjection.makePresentation(
                from: latestSamplingState,
                viewport: viewConfiguration.viewport
              ),
              let projectedExisting = try? CanvasCurveProjector.project(presentation),
              let fallback = projectedExisting.sourceBasis else {
            graphStatus = "samplingWithoutFallback"
            installFrame(
                curve: CanvasProjectedCurve(
                    sourceBasis: nil,
                    status: .samplingWithoutFallback(target: target),
                    viewport: viewConfiguration.viewport,
                    paths: [], diagnostics: [], provenance: []
                ),
                status: graphStatus
            )
            return
        }
        graphStatus = "samplingWithFallback"
        installFrame(
            curve: CanvasProjectedCurve(
                sourceBasis: fallback,
                status: .samplingWithFallback(target: target, fallback: fallback),
                viewport: viewConfiguration.viewport,
                paths: projectedExisting.paths,
                diagnostics: projectedExisting.diagnostics,
                provenance: projectedExisting.provenance
            ),
            status: graphStatus
        )
    }

    private func resampleForCurrentDefinition(
        _ configuration: PlaneViewportConfiguration,
        requestGeneration: UInt64,
        interactive: Bool = false
    ) async {
        guard isLatestSamplingRequest(requestGeneration),
              !Task.isCancelled,
              viewConfiguration.basis == configuration.basis,
              let source = samplingSource() else { return }
        let samplingStart = ProcessInfo.processInfo.systemUptime
        let definitionBasis = source.basis
        do {
            let requestedDomain = try requestedSamplingDomain(for: configuration)
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  viewConfiguration.basis == configuration.basis else { return }
            // A real view can resize before the constructor's initial task installs its
            // definition. Re-admit this source basis with the new viewport instead of
            // assuming the coordinator already has a current function to update.
            let capRevision = (sliderRevision &* 2) &+ (slowEvaluatorEnabled ? 2 : 1)
            let ticket = try await coordinator.acceptDefinition(
                source.input,
                basis: definitionBasis,
                domain: requestedDomain,
                quality: quality,
                budget: samplingBudget(for: source.input.definition, interactive: interactive),
                using: capability(revision: capRevision, delay: slowEvaluatorEnabled ? 0.04 : 0),
                viewConfigurationBasis: configuration.basis,
                samplingViewport: samplingViewport(for: configuration)
            )
            let latestDomain = try? requestedSamplingDomain(for: viewConfiguration)
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  latestDomain == requestedDomain,
                  viewConfiguration.basis == configuration.basis,
                  samplingSource()?.basis == definitionBasis else { return }
            domain = requestedDomain
            currentTicket = ticket
            formulaGraphBarrier.acceptSamplingBasis(ticket.expectedBasis, for: definitionBasis)
            let state = await coordinator.state
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  currentTicket == ticket else { return }
            if !isSliderResamplingInFlight {
                installSamplingState(state)
            }
            let settled = await coordinator.waitUntilSettled(for: ticket)
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  currentTicket == ticket,
                  viewConfiguration.basis == configuration.basis else { return }
            samplingMilliseconds = (ProcessInfo.processInfo.systemUptime - samplingStart) * 1_000
            updateTimingSummary()
            installSamplingState(settled)
        } catch {
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  viewConfiguration.basis == configuration.basis else { return }
            graphStatus = frame.curve.sourceBasis == nil ? "failureWithoutFallback" : "failureWithFallback"
            installFrame(status: graphStatus)
        }
    }

    @discardableResult
    public func acceptRenderInput(_ identity: PlanePlotFrameIdentity) -> Bool {
        if usesWorkspaceDrafts { return frame.identity == identity }
        let accepted = frameFreshness.acceptRenderInput(identity)
        if accepted { renderInputTime = ProcessInfo.processInfo.systemUptime }
        return accepted
    }

    /// Minimal authoring fixture: appends `+1` through FormulaUI events.
    public func addOne() {
        send(.explicitVirtualKey(.insertOperation("+")))
        send(.typedGrapheme("1"))
        send(.boundary(.explicitCommit))
    }

    public func appendDivision() { send(.explicitVirtualKey(.insertOperation("/"))) }

    public func completeDivisionByTwo() {
        if !currentFormulaEndsInDivision {
            send(.explicitVirtualKey(.insertOperation("/")))
        }
        send(.typedGrapheme("2"))
        send(.boundary(.explicitCommit))
    }

    public func insertSineTemplate() { send(.explicitVirtualKey(.sineTemplate)) }

    public func insertFractionTemplate() { send(.explicitVirtualKey(.fractionTemplate)) }

    public func replaceWithEmptyFraction() {
        selectWholeFormula()
        send(.explicitVirtualKey(.fractionTemplate))
    }

    /// Enables or disables bounded observations for subsequent sampling generations.
    /// An active accepted definition is resampled through the ordinary Plane coordinator.
    public var samplingState: PlaneFunctionSamplingState { latestSamplingState }

    public func inspectCurrentSampling(maximumEvents: Int = 4_096) async -> PlaneSamplingInspectionSnapshot {
        let configuration = viewConfiguration
        if isEditingWorkspaceFormula {
            return PlaneSamplingInspectionSnapshot(
                start: .notStarted(.formulaNotSubmitted),
                samplingState: latestSamplingState,
                displayedSourceBasis: frame.curve.sourceBasis,
                displayedStatus: frame.curve.status,
                viewConfigurationBasis: configuration.basis
            )
        }
        guard let source = samplingSource() else {
            return PlaneSamplingInspectionSnapshot(
                start: .notStarted(.noCurrentFunction),
                samplingState: latestSamplingState,
                displayedSourceBasis: frame.curve.sourceBasis,
                displayedStatus: frame.curve.status,
                viewConfigurationBasis: configuration.basis
            )
        }

        if let ticket = currentTicket,
           ticket.functionDefinitionBasis == source.basis,
           ticket.viewConfigurationBasis == configuration.basis {
            let currentTicketMatches: Bool = switch latestSamplingState {
            case .samplingCurrentDefinition(let stateTicket, _),
                 .acceptedCurrentResult(let stateTicket, _),
                 .acceptedCurrentPartialResult(let stateTicket, _): stateTicket == ticket
            case .currentDefinitionSamplingFailure(_, let stateTicket, _, _, _): stateTicket == ticket
            case .noDefinition: false
            }
            if currentTicketMatches {
                return PlaneSamplingInspectionSnapshot(
                    start: .sampled(ticket),
                    samplingState: latestSamplingState,
                    displayedSourceBasis: frame.curve.sourceBasis,
                    displayedStatus: frame.curve.status,
                    viewConfigurationBasis: configuration.basis
                )
            }
        }

        let previousGeneration = currentTicket?.generationIdentity
        let requestGeneration = beginSamplingRequestGeneration()
        activeSamplingDefinitionBasis = source.basis
        await resampleForCurrentDefinition(configuration, requestGeneration: requestGeneration)
        finishSamplingRequest(requestGeneration)

        let state = latestSamplingState
        let ticket = Self.ticket(in: state)
        let start: PlaneSamplingInspectionStart
        if let ticket,
           ticket.generationIdentity != previousGeneration,
           ticket.functionDefinitionBasis == source.basis,
           ticket.viewConfigurationBasis == viewConfiguration.basis {
            start = .sampled(ticket)
        } else {
            start = .notStarted(.noCurrentFunction)
        }
        return PlaneSamplingInspectionSnapshot(
            start: start,
            samplingState: state,
            displayedSourceBasis: frame.curve.sourceBasis,
            displayedStatus: frame.curve.status,
            viewConfigurationBasis: viewConfiguration.basis
        )
    }

    public func toggleSlowEvaluator() {
        slowEvaluatorEnabled.toggle()
        guard let source = samplingSource() else { return }
        let requestGeneration = beginSamplingRequestGeneration()
        let configuration = viewConfiguration
        guard let requestDomain = try? requestedSamplingDomain(for: configuration) else {
            finishSamplingRequest(requestGeneration)
            return
        }
        activeSamplingDefinitionBasis = source.basis
        samplingRequestTask = Task { [weak self] in
            guard let self else { return }
            defer { self.finishSamplingRequest(requestGeneration) }
            guard self.isLatestSamplingRequest(requestGeneration),
                  !Task.isCancelled,
                  self.viewConfiguration.basis == configuration.basis,
                  self.samplingSource()?.basis == source.basis else { return }
            do {
                let ticket = try await self.coordinator.updateSamplingPolicy(
                    domain: requestDomain,
                    quality: self.quality,
                    budget: self.samplingBudget(for: source.input.definition),
                    using: self.capability(
                        revision: self.slowEvaluatorEnabled ? 2 : 1,
                        delay: self.slowEvaluatorEnabled ? 0.04 : 0
                    ),
                    viewConfigurationBasis: configuration.basis,
                    samplingViewport: self.samplingViewport(for: configuration)
                )
                let latestDomain = try? self.requestedSamplingDomain(for: self.viewConfiguration)
                guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                      self.viewConfiguration.basis == configuration.basis,
                      latestDomain == requestDomain,
                      self.samplingSource()?.basis == source.basis else { return }
                self.currentTicket = ticket
                self.formulaGraphBarrier.acceptSamplingBasis(ticket.expectedBasis, for: source.basis)
                let state = await self.coordinator.state
                guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                      self.currentTicket == ticket else { return }
                self.graphStatus = "sampling"
                self.installSamplingState(state)
                let settled = await self.coordinator.waitUntilSettled(for: ticket)
                guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                      self.currentTicket == ticket else { return }
                self.installSamplingState(settled)
            } catch {
                guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                      self.samplingSource()?.basis == source.basis else { return }
                self.graphStatus = "failureWithFallback"
                let state = await self.coordinator.state
                guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
                self.installSamplingState(state)
            }
        }
    }

    public func typeX() {
        send(.typedGrapheme("x"))
        send(.boundary(.explicitCommit))
    }

    public func replaceWithX() {
        selectWholeFormula()
        send(.explicitVirtualKey(.insertSymbol("x")))
    }

    /// Replaces the current notation using FormulaUI selection and a typed sine template.
    public func replaceWithSineX() {
        selectWholeFormula()
        send(.explicitVirtualKey(.sineTemplate))
        setCaret(path: [.item(0), .sineArgument])
        typeX()
    }

    /// Replaces the current notation with a FormulaUI fraction template, then fills 1/x.
    public func replaceWithReciprocalX() {
        selectWholeFormula()
        // A non-empty selection is intentionally wrapped by the fraction command. This
        // validation fixture needs a fresh empty fraction, so delete the selected expression
        // before inserting the template instead of relying on the old replace-selection behavior.
        send(.backspace)
        send(.explicitVirtualKey(.fractionTemplate))
        setCaret(path: [.item(0), .numerator])
        send(.typedGrapheme("1"))
        send(.boundary(.explicitCommit))
        setCaret(path: [.item(0), .denominator])
        typeX()
    }

    public func deleteFunction() async {
        guard let basis = host.functionDefinitionBasis else { return }
        do {
            cancelViewportResamplingIfNeeded()
            _ = try host.deleteFunction(basedOn: basis)
            cacheActiveHost()
            if curveAuthoringMode != .explicit {
                curveRevisions[curveAuthoringMode, default: 0] &+= 1
            }
            if samplingSource() != nil {
                rescheduleCurrentCurve()
            } else {
                formulaRetainsAcceptedDefinition = false
                let requestGeneration = beginSamplingRequestGeneration()
                let oldBasis = activeSamplingDefinitionBasis ?? basis
                defer { finishSamplingRequest(requestGeneration) }
                try await coordinator.removeFunction(basedOn: oldBasis)
                guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
                activeSamplingDefinitionBasis = nil
                currentTicket = nil
                formulaGraphBarrier.removeDefinition()
                hasPendingGraphPresentation = false
                graphStatus = "incomplete curve definition"
                authoringStatus = "Complete every curve component to sample"
                let state = await coordinator.state
                guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
                latestSamplingState = state
                installFrame(curve: try? CanvasCurveProjector.project(CanvasCurvePresentation(
                    sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: viewConfiguration.viewport
                )), status: graphStatus)
            }
        } catch {
            graphStatus = "delete rejected"
        }
    }

    public func currentFrameTransactionCompleted() -> Bool {
        frameFreshness.lastTransactionCompleted == frame.identity
    }

    private func resolveFormulaImmediately(basis: FormulaBasis) {
        guard basis == host.currentEditingFormula.basis,
              let resolution = host.resolveCurrentEditingFormula() else { return }
        switch resolution {
        case .definitionAccepted:
            formulaRetainsAcceptedDefinition = false
            cancelViewportResamplingIfNeeded()
            semanticAcceptanceTime = ProcessInfo.processInfo.systemUptime
            cacheActiveHost()
            if curveAuthoringMode != .explicit {
                curveRevisions[curveAuthoringMode, default: 0] &+= 1
            }
            hasPendingGraphPresentation = false
            rescheduleCurrentCurve()
        case .editingFormulaRetained(let status, _, _, _, _, _):
            formulaRetainsAcceptedDefinition = true
            graphStatus = status.isIncomplete ? "current · Formula incomplete" : "current · semantic rejected"
            authoringStatus = status.isIncomplete
                ? "Incomplete Formula; accepted definition retained"
                : "Formula rejected; accepted definition retained"
            installFrame(status: graphStatus)
        case .stale, .rejectedFormulaEdit, .ignored:
            graphStatus = "current · semantic rejected"
            installFrame(status: graphStatus)
        }
    }

    private func scheduleCurrentCurve(
        formulaBasis: FormulaBasis,
        definitionBasis basis: FunctionDefinitionBasis,
        requestGeneration: UInt64
    ) async {
        guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
              let source = samplingSource(),
              source.basis == basis,
              usesWorkspaceDrafts || host.acceptedSource?.acceptanceBasis.formulaBasis == formulaBasis else { return }
        do {
            let samplingStart = ProcessInfo.processInfo.systemUptime
            let configuration = viewConfiguration
            let requestDomain = try requestedSamplingDomain(for: configuration)
            domain = requestDomain
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  viewConfiguration.basis == configuration.basis else { return }
            let ticket = try await coordinator.acceptDefinition(
                source.input, basis: basis, domain: requestDomain, quality: quality,
                budget: samplingBudget(for: source.input.definition),
                using: capability(
                    revision: slowEvaluatorEnabled ? 2 : 1,
                    delay: slowEvaluatorEnabled ? 0.04 : 0
                ),
                viewConfigurationBasis: configuration.basis,
                samplingViewport: samplingViewport(for: configuration)
            )
            await samplingRequestLifecycleObserver?(
                .coordinatorReturned(generation: requestGeneration, ticket: ticket)
            )
            let latestDomain = try? requestedSamplingDomain(for: viewConfiguration)
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  viewConfiguration.basis == configuration.basis,
                  latestDomain == requestDomain,
                  samplingSource()?.basis == basis,
                  formulaGraphBarrier.acceptedDefinitionBasis == basis,
                  formulaGraphBarrier.definitionSourceFormulaBasis == formulaBasis else {
                await samplingRequestLifecycleObserver?(.discarded(generation: requestGeneration))
                return
            }
            if let semanticAcceptanceTime {
                samplingMilliseconds = (ProcessInfo.processInfo.systemUptime - semanticAcceptanceTime) * 1_000
                self.semanticAcceptanceTime = nil
                updateTimingSummary()
            }
            currentTicket = ticket
            formulaGraphBarrier.acceptSamplingBasis(ticket.expectedBasis, for: basis)
            let currentState = await coordinator.state
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  currentTicket == ticket else { return }
            installSamplingState(currentState)
            if viewConfiguration.basis != configuration.basis {
                installViewConfiguration(viewConfiguration)
            }
            let settled = await coordinator.waitUntilSettled(for: ticket)
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  currentTicket == ticket else { return }
            samplingMilliseconds = (ProcessInfo.processInfo.systemUptime - samplingStart) * 1_000
            updateTimingSummary()
            installSamplingState(settled)
        } catch {
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled,
                  samplingSource()?.basis == basis,
                  formulaGraphBarrier.acceptedDefinitionBasis == basis else { return }
            graphStatus = "failureWithoutFallback"
            let state = await coordinator.state
            guard isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
            installSamplingState(state)
        }
    }

    private func installSamplingState(_ state: PlaneFunctionSamplingState) {
        guard let ticket = Self.ticket(in: state) else {
            guard case .noDefinition = state else { return }
            guard samplingSource() == nil else { return }
            latestSamplingState = state
            let presentation = try? PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: viewport)
            if let presentation, let projected = try? CanvasCurveProjector.project(presentation) {
                hasPendingGraphPresentation = false
                installFrame(curve: projected, status: "noGraph")
            }
            return
        }
        guard currentTicket == ticket,
              samplingSource()?.basis == ticket.functionDefinitionBasis,
              formulaGraphBarrier.acceptedDefinitionBasis == ticket.functionDefinitionBasis,
              formulaGraphBarrier.acceptedSamplingBasis == ticket.expectedBasis else { return }
        latestSamplingState = state

        if case .acceptedCurrentResult(let resultTicket, _) = state {
            guard resultTicket == ticket else { return }
            holdOrInstallCurrentResult(state, ticket: ticket)
            return
        }
        if case .acceptedCurrentPartialResult(let resultTicket, _) = state {
            guard resultTicket == ticket else { return }
            holdOrInstallCurrentResult(state, ticket: ticket)
            return
        }

        guard let presentation = try? PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: viewport),
              let projected = try? CanvasCurveProjector.project(presentation) else { return }
        graphStatus = Self.label(for: presentation.status)
        installFrame(curve: projected, status: graphStatus)
    }

    private func holdOrInstallCurrentResult(_ state: PlaneFunctionSamplingState, ticket: PlaneFunctionSamplingTicket) {
        guard let presentation = try? PlaneCanvasPresentationProjection.makePresentation(from: state, viewport: viewport),
              let projected = try? CanvasCurveProjector.project(presentation),
              let sourceFormulaBasis = formulaGraphBarrier.definitionSourceFormulaBasis else { return }
        let candidate = PendingPlaneGraphPresentation(
            formulaBasis: sourceFormulaBasis,
            definitionBasis: ticket.functionDefinitionBasis,
            samplingBasis: ticket.expectedBasis,
            curve: projected
        )
        if usesWorkspaceDrafts || formulaGraphBarrier.offer(candidate) {
            hasPendingGraphPresentation = false
            graphStatus = Self.label(for: presentation.status)
            installFrame(curve: projected, status: graphStatus)
        } else {
            hasPendingGraphPresentation = true
            graphStatus = "ready · awaiting Formula frame"
            installFrame(status: graphStatus)
        }
    }

    private static func ticket(in state: PlaneFunctionSamplingState) -> PlaneFunctionSamplingTicket? {
        switch state {
        case .noDefinition:
            nil
        case .samplingCurrentDefinition(let ticket, _),
             .acceptedCurrentResult(let ticket, _),
             .acceptedCurrentPartialResult(let ticket, _):
            ticket
        case .currentDefinitionSamplingFailure(_, let ticket, _, _, _):
            ticket
        }
    }

    private static func requestDomain(in state: PlaneFunctionSamplingState) -> SamplingDomain? {
        ticket(in: state)?.request.domain
    }

    /// Revokes the old curve's `current` label as soon as a new accepted definition exists,
    /// before awaiting the coordinator's sampling ticket.
    private func installResamplingFallback(target basis: FunctionDefinitionBasis) {
        let target = CanvasCurveBasis(
            sourceIdentity: basis.identity.rawValue,
            sourceRevision: basis.revision.rawValue,
            samplingDomain: try? CanvasRange(lowerBound: domain.lowerBound, upperBound: domain.upperBound),
            quality: quality.rawValue,
            maximumEvaluations: budget.maximumEvaluations,
            maximumSubdivisions: budget.maximumSubdivisions,
            maximumSubdivisionDepth: budget.maximumSubdivisionDepth
        )
        let fallback = frame.curve.sourceBasis
        let status: CanvasCurvePresentationStatus
        if let fallback {
            status = .samplingWithFallback(target: target, fallback: fallback)
            graphStatus = "samplingWithFallback"
        } else {
            status = .samplingWithoutFallback(target: target)
            graphStatus = "samplingWithoutFallback"
        }
        let projected = CanvasProjectedCurve(
            sourceBasis: fallback,
            status: status,
            viewport: frame.curve.viewport,
            paths: fallback == nil ? [] : frame.curve.paths,
            diagnostics: fallback == nil ? [] : frame.curve.diagnostics,
            provenance: fallback == nil ? [] : frame.curve.provenance
        )
        installFrame(curve: projected, status: graphStatus)
    }

    private var currentFormulaEndsInDivision: Bool {
        guard let last = host.currentEditingFormula.content.last else { return false }
        if case .operation("/") = last { return true }
        return false
    }

    private func samplingBudget(for definition: CurveSamplingDefinition, interactive: Bool = false) -> SamplingBudget {
        if interactive {
            if case .implicit = definition {
                return SamplingBudget(
                    maximumInitialSamples: interactiveBudget.maximumInitialSamples,
                    maximumSubdivisions: 128,
                    maximumEvaluations: 1_536,
                    maximumSubdivisionDepth: 5
                )
            }
            return interactiveBudget
        }
        if case .implicit = definition {
            return SamplingBudget(
                maximumInitialSamples: budget.maximumInitialSamples,
                maximumSubdivisions: budget.maximumSubdivisions,
                maximumEvaluations: 49_152,
                maximumSubdivisionDepth: budget.maximumSubdivisionDepth
            )
        }
        return budget
    }

    private func capability(
        revision: UInt64, delay: TimeInterval, authoringMode: PlaneCurveAuthoringMode? = nil
    ) -> SamplingEvaluationCapability {
        let constants = sliderBindingsByMode[authoringMode ?? curveAuthoringMode] ?? [:]
        if delay == 0 {
            return PlaneScalarSamplingAdapter(revision: revision, constantBindings: constants).capability
        }
        let scalarEvaluator = RealScalarEvaluator()
        let conditionEvaluator = RealConditionEvaluator(scalarEvaluator: scalarEvaluator)
        return SamplingEvaluationCapability(
            revision: revision,
            method: delay == 0 ? "bounded-binary64-real" : "slow-validation-fixture",
            evaluate: { expression, variable, value in
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
                var bindings = constants
                bindings[variable] = value
                return switch scalarEvaluator.evaluate(expression, bindings: bindings) {
                case .value(let result): SamplingPointEvaluation.value(result)
                case .undefined(let reason): SamplingPointEvaluation.undefined(String(describing: reason))
                case .numericalFailure: SamplingPointEvaluation.indeterminate("non-finite or unrepresentable real result")
                case .unsupported(let reason): SamplingPointEvaluation.unsupported(String(describing: reason))
                case .budgetExceeded: SamplingPointEvaluation.budgetExceeded
                }
            },
            evaluateCondition: { condition, variable, value in
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
                let evidence = SamplingConditionEvidence.binary64PointObservation(method: "bounded-binary64-real-condition")
                var bindings = constants
                bindings[variable] = value
                return switch conditionEvaluator.evaluate(condition, bindings: bindings) {
                case .observed(true): SamplingConditionEvaluation.satisfied(evidence)
                case .observed(false): SamplingConditionEvaluation.rejected(evidence)
                case .undefined(let reason): SamplingConditionEvaluation.undefined(String(describing: reason))
                case .unsupported(let reason): SamplingConditionEvaluation.unsupported(String(describing: reason))
                case .numericalFailure: SamplingConditionEvaluation.failure("condition evaluation produced a non-finite or unrepresentable value")
                case .budgetExceeded: SamplingConditionEvaluation.budgetExceeded
                }
            },
            evaluate2D: { expression, firstVar, firstVal, secondVar, secondVal in
                if delay > 0 { Thread.sleep(forTimeInterval: delay) }
                var bindings = constants
                bindings[firstVar] = firstVal
                bindings[secondVar] = secondVal
                return switch scalarEvaluator.evaluate(expression, bindings: bindings) {
                case .value(let result): SamplingPointEvaluation.value(result)
                case .undefined(let reason): SamplingPointEvaluation.undefined(String(describing: reason))
                case .numericalFailure: SamplingPointEvaluation.indeterminate("non-finite or unrepresentable real result")
                case .unsupported(let reason): SamplingPointEvaluation.unsupported(String(describing: reason))
                case .budgetExceeded: SamplingPointEvaluation.budgetExceeded
                }
            }
        )
    }

    func syncSliders(_ sliders: [(name: String, value: Double)], isInteractive: Bool = false) {
        var newValues: [String: Double] = [:]
        for item in sliders {
            newValues[item.name] = item.value
        }
        var changedNames = Set<String>()
        for (name, value) in newValues where sliderValuesByName[name] != value {
            changedNames.insert(name)
        }
        for name in sliderValuesByName.keys where newValues[name] == nil {
            changedNames.insert(name)
        }
        let namesChanged = Set(sliderValuesByName.keys) != Set(newValues.keys)
        sliderValuesByName = newValues

        if namesChanged {
            for (mode, baseScope) in baseAuthoringScopes {
                let reserved: Set<String> = switch mode {
                case .explicit: ["x", "y"]
                case .parametric: ["t"]
                case .polar: ["θ"]
                }
                var modeSymbols = sliderSymbolsByMode[mode] ?? [:]
                let hasRemoved = modeSymbols.keys.contains { newValues[$0] == nil }
                var enrichedScope = hasRemoved ? baseScope : (authoringScopes[mode] ?? baseScope)
                if hasRemoved {
                    modeSymbols.removeAll()
                }
                for name in newValues.keys.sorted() where !reserved.contains(name) && modeSymbols[name] == nil {
                    if let (nextScope, decl) = try? enrichedScope.addingDeclaration(named: name),
                       let sym = try? nextScope.symbol(for: decl) {
                        enrichedScope = nextScope
                        modeSymbols[name] = sym
                    }
                }
                authoringScopes[mode] = enrichedScope
                sliderSymbolsByMode[mode] = modeSymbols
                let externalIDs = Set(modeSymbols.values.map(\.declarationIdentity))
                for component in Self.components(for: mode) {
                    if component == activeAuthoringComponent {
                        host.updateScope(enrichedScope, externalSymbols: externalIDs)
                        workspaceDraftBase?.updateScope(enrichedScope, externalSymbols: externalIDs)
                        componentHosts[component] = host
                    } else if var otherHost = componentHosts[component] {
                        otherHost.updateScope(enrichedScope, externalSymbols: externalIDs)
                        componentHosts[component] = otherHost
                    }
                }
            }
        }

        for (mode, modeSymbols) in sliderSymbolsByMode {
            var bindings: [Symbol: Double] = [:]
            for (name, sym) in modeSymbols {
                if let value = newValues[name] {
                    bindings[sym] = value
                }
            }
            sliderBindingsByMode[mode] = bindings
        }

        if !changedNames.isEmpty {
            sliderRevision &+= 1
            if let source = samplingSource(),
               Self.referencesAnySlider(source.input.definition, names: changedNames) {
                needsHighPrecisionSliderSettle = isInteractive
                scheduleSliderResampling(interactive: isInteractive)
            }
        }
    }

    func settleSliderSampling() {
        guard needsHighPrecisionSliderSettle else { return }
        needsHighPrecisionSliderSettle = false
        scheduleSliderResampling(interactive: false)
    }

    private func scheduleSliderResampling(interactive: Bool) {
        if isSliderResamplingInFlight {
            hasPendingSliderResample = true
            hasPendingSliderResampleInteractive = interactive
            return
        }
        isSliderResamplingInFlight = true
        hasPendingSliderResample = false
        let configuration = viewConfiguration
        let requestGeneration = beginSamplingRequestGeneration()
        viewportResamplingTask?.cancel()
        viewportResamplingTask = Task { [weak self] in
            guard let self else { return }
            await self.resampleForCurrentDefinition(
                configuration,
                requestGeneration: requestGeneration,
                interactive: interactive
            )
            self.finishSamplingRequest(requestGeneration)
            if self.viewportResamplingTask != nil,
               self.isLatestSamplingRequest(requestGeneration) {
                self.viewportResamplingTask = nil
            }
            self.isSliderResamplingInFlight = false
            if self.hasPendingSliderResample {
                let nextInteractive = self.hasPendingSliderResampleInteractive
                self.hasPendingSliderResample = false
                self.scheduleSliderResampling(interactive: nextInteractive)
            }
        }
    }

    private static func referencesAnySlider(_ definition: CurveSamplingDefinition, names: Set<String>) -> Bool {
        let expressions: [Expr] = switch definition {
        case .explicit(let expr): [expr]
        case .implicit(let expr, _): [expr]
        case .parametric(let x, let y): [x, y]
        case .polar(let r): [r]
        }
        for expr in expressions {
            if let symbols = try? expr.symbols(using: .firstStage),
               symbols.contains(where: { names.contains($0.name) }) {
                return true
            }
        }
        return false
    }

    public var workspaceComponents: [PlaneCurveAuthoringComponent] {
        Self.components(for: curveAuthoringMode)
    }

    var workspaceParameterDomain: SamplingDomain? {
        curveAuthoringMode == .explicit ? nil : parameterDomains[curveAuthoringMode]
    }

    func committedNotation(for component: PlaneCurveAuthoringComponent) -> Formula? {
        if component == activeAuthoringComponent {
            return (workspaceDraftBase ?? host).currentEditingFormula
        }
        return componentHosts[component]?.currentEditingFormula
    }

    func committedLayout(for component: PlaneCurveAuthoringComponent) -> CoreTextFormulaLayout? {
        guard let notation = committedNotation(for: component) else { return nil }
        if let current = committedLayouts[component], current.plan.formulaBasis == notation.basis {
            return current
        }
        let layout = try? metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: notation, metrics: $0, request: layoutRequest)
        }
        committedLayouts[component] = layout
        return layout
    }

    /// A presentation projection, not a second authored definition. The two component
    /// formulas remain authoritative for curve evaluation, separate editing and archives.
    func committedWorkspaceDisplayNotation() -> Formula? {
        guard curveAuthoringMode == .parametric else { return committedNotation(for: activeAuthoringComponent) }
        guard let x = committedNotation(for: .parametricX), let y = committedNotation(for: .parametricY),
              !x.content.isEmpty, !y.content.isEmpty else { return nil }
        let basis = [x.basis, y.basis]
        if let cache = parametricDisplayCache, cache.basis == basis { return cache.notation }
        guard let template = try? FormulaTemplate(kind: .parametric(dimensions: 2), branches: [
            .init(.component(0), content: x.content), .init(.component(1), content: y.content)
        ]), let notation = try? Formula(content: [.template(template)]) else { return nil }
        parametricDisplayCache = (basis, notation, nil)
        return notation
    }

    func committedWorkspaceDisplayLayout() -> CoreTextFormulaLayout? {
        guard curveAuthoringMode == .parametric else { return committedLayout(for: activeAuthoringComponent) }
        guard let notation = committedWorkspaceDisplayNotation() else { return nil }
        if let layout = parametricDisplayCache?.layout { return layout }
        let layout = try? metrics.makeLayout {
            try FormulaLayoutEngine.makePlan(for: notation, metrics: $0, request: layoutRequest)
        }
        parametricDisplayCache?.layout = layout
        return layout
    }

    var committedParametricRangeSuffix: String? {
        guard curveAuthoringMode == .parametric, let range = workspaceParameterDomain else { return nil }
        return ",  \(Self.rangeText(range.lowerBound)) ≤ t ≤ \(Self.rangeText(range.upperBound))"
    }

    public func beginWorkspaceDraft(presentsWholeParametric: Bool = true) {
        guard usesWorkspaceDrafts, workspaceDraftBase == nil else { return }
        workspaceDraftBase = host
        workspaceDraftEditorBase = nil
        if presentsWholeParametric, curveAuthoringMode == .parametric,
           let notation = committedWorkspaceDisplayNotation(),
           let x = committedNotation(for: .parametricX),
           let parameter = parameterSymbols[.parametric],
           let position = try? notation.position(at: FormulaAddress(
               path: [.item(0), .templateBranch(.component(0))], location: .sequenceGap(x.content.count)
           )),
           let editor = try? PlaneFunctionDefinitionHost(
               projection: notation, scope: host.scope, parameter: parameter, domainCondition: nil,
               functionIdentity: host.functionIdentity, sessionIdentity: host.sessionIdentity, objectIdentity: host.objectIdentity,
               metrics: metrics, layoutRequest: layoutRequest, initialSelection: .caret(position),
               externalSymbols: host.externalSymbols, initialRegionNotationOnly: true
           ) {
            workspaceDraftEditorBase = editor
            host = editor
            formulaBasis = editor.currentEditingFormula.basis
            installFrame(status: graphStatus)
        }
        authoringStatus = "Edit formula"
        isEditingWorkspaceFormula = true
    }

    static func linearizedComparison(_ formula: Formula) throws -> Formula {
        guard formula.content.count == 1,
              case .condition(.comparison(let op, let lhs, let rhs)) = formula.content[0] else { return formula }
        return try Formula(content: lhs + [.typedOperation(op.notationOperator)] + rhs)
    }

    /// Keep the v4–v7 archive notation for a single relation, but restore it
    /// into the v8 linear editor. Unsupported draft notation is not archived.
    static func archivedComparison(_ formula: Formula) throws -> Formula {
        let comparisons = formula.content.indices.filter {
            if case .typedOperation(let op) = formula.content[$0] { return op.comparison != nil }
            return false
        }
        guard comparisons.count == 1, let i = comparisons.first,
              case .typedOperation(let op) = formula.content[i], let relation = op.comparison else { return formula }
        return try Formula(content: [.condition(.comparison(relation,
            lhs: Array(formula.content[..<i]), rhs: Array(formula.content[(i + 1)...])))])
    }

    enum RegionRoute {
        case notRegion, unsupported, unsupportedComplex(String), supported(PlaneWorkspaceRegion)
    }

    static func regionRoute(_ formula:Formula,in scope:SymbolScope)->RegionRoute {
        func isInequality(_ node:FormulaNode)->Bool {
            switch node {
            case .condition(.comparison(let op,_,_)):
                return [.lessThan,.lessThanOrEqual,.greaterThan,.greaterThanOrEqual].contains(op)
            case .typedOperation(let op):
                guard let relation = op.comparison else { return false }
                return [.lessThan,.lessThanOrEqual,.greaterThan,.greaterThanOrEqual].contains(relation)
            case .condition(.allOf(let children)): return children.contains(where:isInequality)
            default:return false
            }
        }
        guard formula.content.contains(where:isInequality) else { return .notRegion }
        let source:Formula
        if formula.content.count == 3,
           case .typedOperation(let op)=formula.content[1],op == .logicalAnd || op == .intersection,
           case .condition = formula.content[0],case .condition = formula.content[2],
           let combined=try? Formula(content:[.condition(.allOf([formula.content[0],formula.content[2]]))]) {
            source=combined
        } else { source=formula }
        // A bound real z (e.g. a user slider) is not silently rebound.
        if case .unresolved = scope.lookup(named:"z"),
           let (complexScope, declaration) = try? SymbolScope().addingDeclaration(named:"z"),
           let symbol = try? complexScope.symbol(for:declaration),
           case .condition(let parsed) = source.interpret(as:.condition,in:complexScope),
           let complex = PlaneWorkspaceRegion.resolveComplexMagnitude(parsed.condition,symbol:symbol) {
            if let reason = complex.complexMagnitudeUnsupportedReason { return .unsupportedComplex(reason) }
            return .supported(complex)
        }
        guard case .condition(let value)=source.interpret(as:.condition,in:scope),
              let region=PlaneWorkspaceRegion.resolve(value.condition) else { return .unsupported }
        return .supported(region)
    }

    @discardableResult
    func commitWorkspaceDraft(
        queueIfSampling: Bool = false,
        afterCommit: (() -> Void)? = nil
    ) -> Bool {
        let before=keyboardSnapshot()
        let hadDraft=workspaceDraftBase != nil
        let result=applyWorkspaceDraft(queueIfSampling:queueIfSampling,afterCommit:afterCommit)
        if let before,let after=keyboardSnapshot() {
            keyboardDiagnostics?.append(row:workspaceObjectID,phase:"commit",action:hadDraft ? (result ? "accepted" : "not-accepted") : "no-draft",
                                        handled:result,before:before,after:after)
        }
        return result
    }

    private func resolveWorkspaceParametricTemplate(
        _ template: FormulaTemplate
    ) throws -> (x: PlaneFunctionDefinitionHost, y: PlaneFunctionDefinitionHost) {
        guard case .parametric(2) = template.kind,
              let xNodes = template.content(for: .component(0)), !xNodes.isEmpty,
              let yNodes = template.content(for: .component(1)), !yNodes.isEmpty else {
            throw PlaneFunctionDefinitionHostError.initialFormulaDoesNotInterpret
        }
        try ensureComponentHost(.parametricX)
        try ensureComponentHost(.parametricY)
        guard let scope = authoringScopes[.parametric], let parameter = parameterSymbols[.parametric],
              let oldX = componentHosts[.parametricX], let oldY = componentHosts[.parametricY] else {
            throw PlaneFunctionDefinitionHostError.initialFormulaDoesNotInterpret
        }
        let external = Set((sliderSymbolsByMode[.parametric] ?? [:]).values.map { $0.declarationIdentity })
        func resolve(_ nodes: [FormulaNode], using old: PlaneFunctionDefinitionHost) throws -> PlaneFunctionDefinitionHost {
            try PlaneFunctionDefinitionHost(
                projection: Formula(content: nodes), scope: scope, parameter: parameter,
                domainCondition: nil, functionIdentity: old.functionIdentity,
                sessionIdentity: old.sessionIdentity, objectIdentity: old.objectIdentity,
                metrics: metrics, layoutRequest: layoutRequest, externalSymbols: external
            )
        }
        return (try resolve(xNodes, using: oldX), try resolve(yNodes, using: oldY))
    }

    private func commitWorkspaceParametricTemplate(
        _ formula: Formula, restoring base: PlaneFunctionDefinitionHost
    ) -> Bool {
        do {
            let input = try PlaneParametricTemplateInput(formula)
            let (nextX, nextY) = try resolveWorkspaceParametricTemplate(input.template)
            // Publish only after both components resolve in the same parameter scope.
            componentHosts[activeAuthoringComponent] = base
            componentHosts[.parametricX] = nextX
            componentHosts[.parametricY] = nextY
            host = nextX
            curveAuthoringMode = .parametric
            activeAuthoringComponent = .parametricX
            formulaBasis = host.currentEditingFormula.basis
            if let selectedDomain = input.domain ?? parameterDomains[.parametric] {
                parameterDomains[.parametric] = selectedDomain
                domain = selectedDomain
                parameterRangeLowerText = Self.rangeText(selectedDomain.lowerBound)
                parameterRangeUpperText = Self.rangeText(selectedDomain.upperBound)
                parameterRangeError = nil
            }
            workspaceDraftBase = nil
            workspaceDraftEditorBase = nil
            isEditingWorkspaceFormula = false
            invalidateWorkspacePreview()
            curveRevisions[.parametric, default: 0] &+= 1
            rescheduleCurrentCurve()
            return true
        } catch {
            keyboardFeedback = Self.parametricInputStatus(error)
            authoringStatus = keyboardFeedback
            return false
        }
    }

    private static func parametricInputStatus(_ error: Error) -> String {
        switch error {
        case PlaneParametricTemplateInput.Failure.openRangeUnsupported:
            return "逗号后的范围目前只支持闭区间，例如 0≤t≤2π"
        case PlaneParametricTemplateInput.Failure.invalidRange:
            return "请在逗号后补全 t 的两个范围端点，例如 0≤t≤2π"
        default:
            return "参数方程需要两个关于 t 的完整实数表达式"
        }
    }

    private static func isPiecewiseFormula(_ formula: Formula) -> Bool {
        PlaneKeyboardPiecewiseCurve.recognizes(formula)
    }

    private func piecewiseStatus(for error: Error) -> String {
        switch error {
        case PlaneKeyboardPiecewiseCurve.Failure.invalidValue(let row):
            "第 \(row + 1) 段需要完整的 x 表达式"
        case PlaneKeyboardPiecewiseCurve.Failure.invalidInterval(let row):
            "第 \(row + 1) 段需要 x 的区间，例如 x<1"
        case PlaneKeyboardPiecewiseCurve.Failure.overlap(let first, let second):
            "第 \(first + 1) 段和第 \(second + 1) 段的定义域重叠"
        default: "无法绘制这个分段函数"
        }
    }

    private func scheduleCommittedPiecewise(_ piecewise: PlaneKeyboardPiecewiseCurve, requestGeneration: UInt64) {
        let previousBasis = activeSamplingDefinitionBasis
        activeSamplingDefinitionBasis = nil
        currentTicket = nil
        formulaRetainsAcceptedDefinition = false
        formulaGraphBarrier.removeDefinition()
        let configuration = viewConfiguration
        let identity = workspaceObjectID
        let capability = capability(revision: 1, delay: 0)
        guard let domain = try? requestedSamplingDomain(for: configuration) else {
            finishSamplingRequest(requestGeneration)
            return
        }
        let cancellation = SamplingCancellation()
        samplingRequestTask = Task { [weak self] in
            guard let self else { return }
            defer { self.finishSamplingRequest(requestGeneration) }
            if let previousBasis { try? await self.coordinator.removeFunction(basedOn: previousBasis) }
            guard self.isLatestSamplingRequest(requestGeneration), !Task.isCancelled else { return }
            let candidate = await withTaskCancellationHandler {
                await Task.detached {
                    try? piecewise.projected(domain: domain, viewport: configuration.viewport, identity: identity,
                        revision: requestGeneration, capability: capability, cancellation: cancellation)
                }.value
            } onCancel: { cancellation.cancel() }
            guard self.isLatestSamplingRequest(requestGeneration), self.workspaceHasPiecewiseCurve,
                  self.viewConfiguration.basis == configuration.basis, !Task.isCancelled else { return }
            self.graphStatus = candidate == nil ? "无法采样分段函数" : "分段函数"
            let empty = try? CanvasCurveProjector.project(CanvasCurvePresentation(
                sourceBasis: nil, status: .noGraph, segments: [], diagnostics: [], viewport: configuration.viewport
            ))
            self.installFrame(curve: candidate ?? empty, status: self.graphStatus)
        }
    }

    private func schedulePiecewiseDraftPreview(_ piecewise: PlaneKeyboardPiecewiseCurve) {
        let generation = workspaceDraftGeneration
        let configuration = viewConfiguration
        guard let domain = try? requestedSamplingDomain(for: configuration) else { return }
        let capability = capability(revision: 1, delay: 0)
        let cancellation = SamplingCancellation()
        setWorkspaceDraftSampling(true)
        workspaceDraftTaskGeneration = generation
        workspaceDraftTask = Task { [weak self] in
            defer {
                if let self, self.workspaceDraftTaskGeneration == generation {
                    self.workspaceDraftTask = nil
                    self.workspaceDraftTaskGeneration = nil
                    self.setWorkspaceDraftSampling(false)
                }
            }
            let candidate = await withTaskCancellationHandler {
                await Task.detached {
                    try? piecewise.projected(domain: domain, viewport: configuration.viewport, identity: generation,
                        revision: 0, capability: capability, cancellation: cancellation)
                }.value
            } onCancel: { cancellation.cancel() }
            guard let self, !Task.isCancelled, self.isEditingWorkspaceFormula,
                  self.workspaceDraftGeneration == generation,
                  self.viewConfiguration.basis == configuration.basis else { return }
            self.workspaceDraftCurve = candidate
            if candidate == nil {
                self.authoringStatus = "无法预览分段函数"
            } else if let issue = piecewise.firstDraftIssue {
                self.authoringStatus = "预览 \(piecewise.branchCount) 段；" + self.piecewiseStatus(for: issue)
            } else {
                self.authoringStatus = "回车确认分段函数"
            }
        }
    }

    private func applyWorkspaceDraft(queueIfSampling:Bool,afterCommit:(()->Void)?) -> Bool {
        guard let base = workspaceDraftBase else { return true }
        send(.boundary(.enter))
        guard host.currentEditingFormula.content != (workspaceDraftEditorBase ?? base).currentEditingFormula.content else {
            cancelWorkspaceDraft()
            return true
        }
        if PlaneParametricTemplateInput.recognizes(host.currentEditingFormula) {
            return commitWorkspaceParametricTemplate(host.currentEditingFormula, restoring: base)
        }
        if curveAuthoringMode == .explicit, Self.isPiecewiseFormula(host.currentEditingFormula) {
            do {
                committedPiecewise = try PlaneKeyboardPiecewiseCurve(host.currentEditingFormula, scope: host.scope, parameter: x)
                committedPlaneRegion = nil
                workspaceDraftBase = nil
                workspaceDraftEditorBase = nil
                isEditingWorkspaceFormula = false
                invalidateWorkspacePreview()
                authoringStatus = "分段函数已确认"
                rescheduleCurrentCurve()
                return true
            } catch {
                authoringStatus = piecewiseStatus(for: error)
                keyboardFeedback = authoringStatus
                return false
            }
        }
        if curveAuthoringMode == .explicit {
            switch Self.regionRoute(host.currentEditingFormula,in:host.scope) {
            case .supported(let region):
                committedPlaneRegion=region
                committedPiecewise=nil
                workspaceDraftBase = nil
                workspaceDraftEditorBase = nil
                isEditingWorkspaceFormula=false
                invalidateWorkspacePreview()
                authoringStatus=region.isEmptyComplexMagnitude ? "复模集合：空集" :
                    (region.isComplexMagnitude ? "复模集合" : "集合")
                rescheduleCurrentCurve()
                return true
            case .unsupportedComplex(let reason):
                authoringStatus=reason
                keyboardFeedback=reason
                return false
            case .unsupported:
                authoringStatus="这个不等式还不能绘制；请补全或修改"
                keyboardFeedback=authoringStatus
                return false
            case .notRegion: break
            }
        }
        guard workspaceDraftReady else {
            if queueIfSampling, workspaceDraftTaskGeneration == workspaceDraftGeneration {
                commitWhenReady = true
                afterDeferredCommit = afterCommit
            }
            return false
        }
        guard case .definitionAccepted? = host.commitWorkspaceEditingFormula(from: base) else {
            authoringStatus = "Could not apply formula"
            return false
        }
        if curveAuthoringMode == .explicit {
            committedPlaneRegion = nil
            committedPiecewise = nil
        }
        workspaceDraftBase = nil
        workspaceDraftEditorBase = nil
        isEditingWorkspaceFormula = false
        if curveAuthoringMode != .explicit {
            curveRevisions[curveAuthoringMode, default: 0] &+= 1
        }
        cacheActiveHost()
        rescheduleCurrentCurve()
        invalidateWorkspacePreview()
        return true
    }

    public func cancelWorkspaceDraft() {
        guard let base = workspaceDraftBase else { return }
        invalidateWorkspacePreview()
        host = base
        workspaceDraftBase = nil
        workspaceDraftEditorBase = nil
        formulaBasis = host.currentEditingFormula.basis
        cacheActiveHost()
        isEditingWorkspaceFormula = false
        authoringStatus = "Ready"
        installFrame(status: graphStatus)
    }

    /// Only explicit keyboard/button confirmation receives a geometry callback.
    /// Draft departure and normal commits intentionally cannot perform geometry writes.
    @discardableResult
    func confirmWorkspaceInput(commitCircle: ((PlaneGeometryCircleCommand) throws -> Void)? = nil) -> Bool {
        if commitCircle != nil, isEditingWorkspaceFormula, curveAuthoringMode == .explicit,
           let formula = host.projectedDraftFormula(),
           PlaneGeometryCircleCommand.awaitsSecondOpen(formula, caret: host.selection.caretPosition) {
            send(.backspace)
            receiveKeyboardIntent(.insertGroup(.parentheses))
        }
        if let commitCircle, isEditingWorkspaceFormula, curveAuthoringMode == .explicit,
           let formula = host.projectedDraftFormula(), PlaneGeometryCircleCommand.hasFormulaPrefix(formula) {
            do {
                let command = try PlaneGeometryCircleCommand(formula: formula)
                try commitCircle(command)
                cancelWorkspaceDraft()
                authoringStatus = "已新增圆 C"
                return true
            } catch {
                authoringStatus = "未创建圆。请输入圆((0,0),(3,4))，坐标使用整数或分数。"
                keyboardFeedback = authoringStatus
                return false
            }
        }
        return commitWorkspaceDraft(queueIfSampling: true)
    }

    func handleWorkspaceFormulaKey(
        _ event: NSEvent, commitCircle: ((PlaneGeometryCircleCommand) throws -> Void)? = nil
    ) -> Bool {
        let before=keyboardSnapshot(),prior=keyboardOrigin
        keyboardOrigin="physical"
        let handled=routeWorkspaceFormulaKey(event, commitCircle: commitCircle)
        keyboardOrigin=prior
        if handled,let before,let after=keyboardSnapshot() {
            let flags=event.modifierFlags
            let modifiers:[(NSEvent.ModifierFlags,String)]=[(.shift,"shift"),(.option,"option"),(.command,"command"),(.control,"control")]
            let translated=event.characters ?? event.charactersIgnoringModifiers
            let raw=flags.contains(.command) || flags.contains(.control) ? nil : translated?.first.flatMap {
                $0.isLetter || $0.isNumber || "=<>≤≥≠+-−*/×÷^_.()[]{}π√".contains($0) ? String($0) : nil
            }
            let fallback=usesPhysicalKeyFallback(for: event, translated: translated)
            keyboardDiagnostics?.append(row:workspaceObjectID,phase:"physical",action:handled ? "handled":"ignored",
                                        glyph:raw,keyCode:event.keyCode,modifiers:modifiers.filter{flags.contains($0.0)}.map(\.1),
                                        fallback:fallback,handled:handled,before:before,after:after)
        }
        return handled
    }

    private func routeWorkspaceFormulaKey(
        _ event: NSEvent, commitCircle: ((PlaneGeometryCircleCommand) throws -> Void)?
    ) -> Bool {
        let modifiers = event.modifierFlags
        if modifiers.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a":
                selectWholeFormula()
                return true
            case "z":
                receiveKeyboardIntent(modifiers.contains(.shift) ? .redo : .undo)
                return true
            default:
                return false
            }
        }
        guard !modifiers.contains(.control) else { return false }
        switch event.keyCode {
        case 36, 76: _ = confirmWorkspaceInput(commitCircle: commitCircle); return true
        case 53: cancelWorkspaceDraft(); return true
        case 51: receiveKeyboardIntent(.deleteBackward); return true
        case 117:
            send(.moveHorizontal(.right))
            receiveKeyboardIntent(.deleteBackward)
            return true
        case 123...126: return false
        default: break
        }
        let inputCharacters = event.characters ?? event.charactersIgnoringModifiers
        let character = inputCharacters?.count == 1
            ? inputCharacters?.first
            : usesPhysicalKeyFallback(for: event, translated: inputCharacters)
                ? physicalKeyCharacter(for: event.keyCode, shift: modifiers.contains(.shift)) : nil
        guard let character else { return false }
        // The geometry command is a literal command, not a math group that wraps
        // the previous atom. Admit punctuation only in this opt-in, named route.
        if commitCircle != nil, isEditingWorkspaceFormula, curveAuthoringMode == .explicit,
           let formula = host.projectedDraftFormula() {
            if character != "(", PlaneGeometryCircleCommand.awaitsSecondOpen(formula, caret: host.selection.caretPosition) {
                // A single parenthesis followed by ordinary input belongs to the
                // existing Formula editor, including its previous-atom behavior.
                send(.backspace)
                receiveKeyboardIntent(.insertGroup(.parentheses))
            } else if "(),，/".contains(character),
                      PlaneGeometryCircleCommand.hasFormulaPrefix(formula, starting: character == "(") {
                send(.explicitVirtualKey(.insertOperation(character == "，" ? "," : String(character))))
                return true
            }
        }

        switch character {
        case "+": receiveKeyboardIntent(.insertOperator(.add))
        case "-", "−": receiveKeyboardIntent(.insertOperator(.subtract))
        case "*", "×", "·": receiveKeyboardIntent(.insertOperator(.multiply))
        case "/", "÷": receiveKeyboardIntent(.insertFraction)
        case "^": receiveKeyboardIntent(.insertSuperscript)
        case "_": receiveKeyboardIntent(.insertSubscript)
        case "(": receiveKeyboardIntent(.insertGroup(.parentheses))
        case "[": receiveKeyboardIntent(.insertGroup(.brackets))
        case "{": receiveKeyboardIntent(.insertGroup(.braces))
        case ")", "]", "}": send(.moveHorizontal(.right))
        case ",", "，":
            guard PlaneParametricTemplateInput.recognizes(host.currentEditingFormula) else { return false }
            if host.currentEditingFormula.content.count == 1 {
                send(.boundary(.tap))
                let formula = host.currentEditingFormula
                if let edge = try? formula.position(at: FormulaAddress(location: .sequenceGap(1))) {
                    installFormulaSelection(.caret(edge))
                }
            }
            send(.explicitVirtualKey(.insertOperation(",")))
        case "=": receiveKeyboardIntent(.insertComparison(.equal))
        case "<": receiveKeyboardIntent(.insertComparison(.lessThan))
        case ">": receiveKeyboardIntent(.insertComparison(.greaterThan))
        case "≤": receiveKeyboardIntent(.insertComparison(.lessThanOrEqual))
        case "≥": receiveKeyboardIntent(.insertComparison(.greaterThanOrEqual))
        case "≠": receiveKeyboardIntent(.insertComparison(.notEqual))
        case "π": receiveKeyboardIntent(.insertPi)
        case "±": receiveKeyboardIntent(.insertOperator(.plusMinus))
        case "!": receiveKeyboardIntent(.insertOperator(.factorial))
        case "∞": receiveKeyboardIntent(.insertOperator(.infinity))
        case "√": receiveKeyboardIntent(.insertSquareRoot)
        case " ": send(.boundary(.tap))
        default:
            if character.isNumber || character == "." {
                send(.typedGrapheme(character))
                send(.boundary(.explicitCommit))
            } else if character.isLetter {
                receiveKeyboardIntent(.insertSymbol(String(character)))
            } else {
                return false
            }
        }
        return true
    }

    /// AppKit can deliver keyDown events without translated characters while a
    /// non-text control owns first responder. Keep a US-position + numpad fallback
    /// for those events; the active input source's characters always take priority.
    private func usesPhysicalKeyFallback(for event: NSEvent, translated: String?) -> Bool {
        let flags = event.modifierFlags
        return (translated?.isEmpty ?? true)
            && flags.intersection([.option, .control, .command]).isEmpty
            && physicalKeyCharacter(for: event.keyCode, shift: flags.contains(.shift)) != nil
    }

    private func physicalKeyCharacter(for keyCode: UInt16,shift:Bool) -> Character? {
        switch keyCode {
        case 18: shift ? "!" : "1"
        case 19: shift ? nil : "2"
        case 20: shift ? nil : "3"
        case 21: shift ? nil : "4"
        case 23: shift ? nil : "5"
        case 22: shift ? "^" : "6"
        case 26: shift ? nil : "7"
        case 28: shift ? "*" : "8"
        case 25: shift ? "(" : "9"
        case 29: shift ? ")" : "0"
        case 82: "0"
        case 83: "1"
        case 84: "2"
        case 85: "3"
        case 86: "4"
        case 87: "5"
        case 88: "6"
        case 89: "7"
        case 91: "8"
        case 92: "9"
        case 65: "."
        case 67: "*"
        case 69: "+"
        case 75: "/"
        case 78: "-"
        case 81: "="
        case 0: "a"
        case 11: "b"
        case 8: "c"
        case 2: "d"
        case 14: "e"
        case 3: "f"
        case 5: "g"
        case 4: "h"
        case 34: "i"
        case 38: "j"
        case 40: "k"
        case 37: "l"
        case 46: "m"
        case 45: "n"
        case 31: "o"
        case 35: "p"
        case 12: "q"
        case 15: "r"
        case 1: "s"
        case 17: "t"
        case 32: "u"
        case 9: "v"
        case 13: "w"
        case 7: "x"
        case 16: "y"
        case 6: "z"
        case 24: shift ? "+" : "="
        case 27: shift ? "_" : "-"
        case 30: shift ? "}" : "]"
        case 33: shift ? "{" : "["
        case 44: shift ? nil : "/"
        case 43: shift ? "<" : ","
        case 47: shift ? ">" : "."
        default: nil
        }
    }

    private func invalidateWorkspacePreview() {
        workspaceDraftGeneration = UUID()
        workspaceDraftTask?.cancel()
        workspaceDraftReady = false
        commitWhenReady = false
        afterDeferredCommit = nil
        workspaceDraftCurve = nil
        workspaceDraftRegion = nil
    }

    private func scheduleWorkspacePreview() {
        let queuedCommit = commitWhenReady
        let completion = afterDeferredCommit
        invalidateWorkspacePreview()
        let editingPiecewise = curveAuthoringMode == .explicit && Self.isPiecewiseFormula(host.currentEditingFormula)
        let visibleFormula = editingPiecewise ? host.projectedDraftFormula() : host.currentEditingFormula
        guard let base = workspaceDraftBase, let visibleFormula,
              visibleFormula.content != (workspaceDraftEditorBase ?? base).currentEditingFormula.content else {
            authoringStatus = "Edit formula"
            return
        }
        if editingPiecewise {
            do {
                let piecewise = try PlaneKeyboardPiecewiseCurve(previewing: visibleFormula, scope: host.scope, parameter: x)
                if piecewise.branchCount == 0 {
                    authoringStatus = piecewise.firstDraftIssue.map { piecewiseStatus(for: $0) } ?? "填好一段的式子和范围即可预览"
                } else {
                    schedulePiecewiseDraftPreview(piecewise)
                }
            } catch {
                authoringStatus = piecewiseStatus(for: error)
            }
            return
        }
        if curveAuthoringMode == .explicit, !PlaneParametricTemplateInput.recognizes(host.currentEditingFormula) {
            switch Self.regionRoute(host.currentEditingFormula,in:host.scope) {
            case .supported(let region):
                workspaceDraftRegion=region
                if let label = Self.realDegeneracyLabel(region) {
                    authoringStatus = "\(label)；回车确认集合"
                } else {
                    authoringStatus=region.isEmptyComplexMagnitude ? "空集；回车确认复模集合" :
                        (region.isComplexMagnitude ? "回车确认复模集合" : "回车确认集合")
                }
                return
            case .unsupportedComplex(let reason):
                authoringStatus=reason
                return
            case .unsupported:
                authoringStatus="补全不等式，或使用支持的集合形式"
                return
            case .notRegion: break
            }
        }
        var candidateHost = host
        let previewResolution = candidateHost.resolveCurrentEditingFormula()
        let previewSource: (input: PlaneFunctionDownstreamInput, basis: FunctionDefinitionBasis)?
        var previewMode = curveAuthoringMode
        var inlineDomain: SamplingDomain?
        let notation = host.currentEditingFormula
        if PlaneParametricTemplateInput.recognizes(notation) {
            let submitted: PlaneParametricTemplateInput
            do { submitted = try PlaneParametricTemplateInput(notation) }
            catch { authoringStatus = Self.parametricInputStatus(error); return }
            guard let leading = try? resolveWorkspaceParametricTemplate(submitted.template),
                  let xInput = leading.x.downstreamInput, let yInput = leading.y.downstreamInput,
                  let t = parameterSymbols[.parametric] else {
                authoringStatus = "补全两个关于 t 的分量即可预览"
                return
            }
            let input = PlaneFunctionDownstreamInput(
                functionIdentity: .init(rawValue: workspaceDraftGeneration),
                definition: .parametric(x: xInput.output, y: yInput.output),
                parameter: t,
                domainCondition: Self.combinedCondition(xInput.domainCondition, yInput.domainCondition),
                sourceRevision: 0
            )
            previewSource = (input, input.definitionBasis)
            previewMode = .parametric
            inlineDomain = submitted.domain
        } else if case .definitionAccepted? = previewResolution {
            previewSource = samplingSource(overridingActiveHost: candidateHost)
        } else if previewResolution == nil,
                  case .expression(let interpretation) = host.currentEditingFormula.interpret(as: .expression, in: host.scope),
                  let definition = try? FunctionDefinition(
                    identity: host.functionIdentity,
                    parameters: [host.parameter],
                    output: interpretation.expression,
                    condition: host.acceptedFunctionDefinition?.condition,
                    in: host.scope,
                    allowedExternalSymbols: host.externalSymbols
                  ),
                  curveAuthoringMode == .explicit {
            let input = PlaneFunctionDownstreamInput(
                functionIdentity: definition.identity,
                definition: .explicit(definition.output),
                parameter: definition.parameters[0].symbol,
                domainCondition: definition.condition,
                sourceRevision: host.graphDefinitionRevision.rawValue
            )
            previewSource = (input, FunctionDefinitionBasis(identity: definition.identity, revision: host.graphDefinitionRevision))
        } else {
            previewSource = nil
        }
        guard let candidate = previewSource,
              let requestDomain = inlineDomain ?? (previewMode != curveAuthoringMode
                ? parameterDomains[previewMode] : (try? requestedSamplingDomain(for: viewConfiguration))) else {
            authoringStatus = candidateHost.candidateStatus.isIncomplete
                ? "Complete the formula to preview" : "Formula cannot be plotted"
            return
        }
        let generation = workspaceDraftGeneration
        let input = PlaneFunctionDownstreamInput(
            functionIdentity: FunctionDefinitionIdentity(rawValue: generation),
            definition: candidate.input.definition,
            parameter: candidate.input.parameter,
            domainCondition: candidate.input.domainCondition,
            sourceRevision: 0
        )
        let configuration = viewConfiguration
        let samplingViewport = samplingViewport(for: configuration)
        let capability = capability(revision: 1, delay: 0, authoringMode: previewMode)
        let preview = PlaneLiveFunctionSamplingCoordinator()
        let prior = workspaceDraftTask
        let quality = SamplingQuality.interactivePreview
        let budget = samplingBudget(for: input.definition)
        commitWhenReady = queuedCommit
        afterDeferredCommit = completion
        setWorkspaceDraftSampling(true)
        authoringStatus = "Updating preview…"
        workspaceDraftTaskGeneration = generation
        workspaceDraftTask = Task { [weak self] in
            defer {
                if let self, self.workspaceDraftTaskGeneration == generation {
                    self.workspaceDraftTask = nil
                    self.workspaceDraftTaskGeneration = nil
                    self.setWorkspaceDraftSampling(false)
                }
            }
            await prior?.value
            guard !Task.isCancelled else { return }
            enum DraftPreviewOutcome {
                case ready(CanvasProjectedCurve)
                case unavailable
                case failed(String)
            }
            let outcome = await withTaskCancellationHandler {
                do {
                    let ticket = try await preview.acceptDefinition(
                        input, basis: input.definitionBasis, domain: requestDomain,
                        quality: quality, budget: budget, using: capability,
                        viewConfigurationBasis: configuration.basis, samplingViewport: samplingViewport
                    )
                    guard !Task.isCancelled else {
                        await preview.cancelActiveSampling()
                        return DraftPreviewOutcome.unavailable
                    }
                    let state = await preview.waitUntilSettled(for: ticket)
                    switch state {
                    case .acceptedCurrentResult(let accepted, _), .acceptedCurrentPartialResult(let accepted, _):
                        guard accepted == ticket else { return .unavailable }
                        let presentation = try PlaneCanvasPresentationProjection.makePresentation(
                            from: state, viewport: configuration.viewport
                        )
                        let curve = try CanvasCurveProjector.project(presentation)
                        return curve.paths.isEmpty ? .unavailable : .ready(curve)
                    default:
                        return .unavailable
                    }
                } catch {
                    return .failed("Preview failed: \(error)")
                }
            } onCancel: {
                Task { await preview.cancelActiveSampling() }
            }
            guard let self, !Task.isCancelled, self.isEditingWorkspaceFormula,
                  self.workspaceDraftGeneration == generation,
                  self.viewConfiguration.basis == configuration.basis else { return }
            switch outcome {
            case .ready(let result):
                self.workspaceDraftCurve = result
                self.workspaceDraftReady = true
                self.authoringStatus = "Preview ready"
                if self.commitWhenReady {
                    let completion = self.afterDeferredCommit
                    if self.commitWorkspaceDraft() { completion?() }
                }
            case .unavailable:
                self.workspaceDraftCurve = nil
                self.workspaceDraftReady = false
                self.authoringStatus = "Preview could not be plotted"
            case .failed(let message):
                self.workspaceDraftCurve = nil
                self.workspaceDraftReady = false
                self.authoringStatus = message
            }
        }
    }

    private func updateTimingSummary() {
        func value(_ milliseconds: Double?) -> String {
            milliseconds.map { String(format: "%.2f ms", $0) } ?? "—"
        }
        timingSummary = "layout \(value(formulaLayoutMilliseconds)) · frame \(value(formulaFrameMilliseconds)) · sampling \(value(samplingMilliseconds))"
    }

    private func installFrame(curve: CanvasProjectedCurve? = nil, status: String) {
        let currentBasis = host.currentEditingFormula.basis
        if lastFormulaFrameBasis != currentBasis {
            formulaFrameCounter &+= 1
            currentFormulaFrameIdentity = FormulaFrameIdentity(rawValue: formulaFrameCounter)
            lastFormulaFrameBasis = currentBasis
            formulaGraphBarrier.beginFormulaFrame(basis: currentBasis, identity: currentFormulaFrameIdentity)
            formulaFrameFreshness.setDesired(currentFormulaFrameIdentity)
        }
        frameCounter &+= 1
        let currentViewport = viewConfiguration.viewport
        let candidateCurve = curve ?? frame.curve
        let synchronizedCurve: CanvasProjectedCurve
        if isViewportGestureActive {
            synchronizedCurve = candidateCurve
        } else {
            do {
                synchronizedCurve = try Self.reproject(candidateCurve, into: currentViewport)
            } catch {
                keyboardFeedback = "Curve reprojection failed: \(error)"
                synchronizedCurve = (try? CanvasCurveProjector.project(CanvasCurvePresentation(
                    sourceBasis: candidateCurve.sourceBasis,
                    status: .noGraph,
                    segments: [],
                    diagnostics: [],
                    viewport: currentViewport
                ))) ?? candidateCurve
            }
        }
        let formulaLayout: CoreTextFormulaLayout?
        if frame.formulaBasis == currentBasis {
            formulaLayout = frame.formula
        } else {
            do {
                formulaLayout = try metrics.makeLayout {
                    try FormulaLayoutEngine.makePlan(for: host.currentEditingFormula, metrics: $0, request: layoutRequest)
                }
            } catch {
                keyboardFeedback = "Formula layout failed: \(error)"
                formulaLayout = nil
            }
        }
        let next = PlaneRealtimePlotFrame(
            identity: PlanePlotFrameIdentity(rawValue: frameCounter),
            formulaFrameIdentity: currentFormulaFrameIdentity,
            formulaBasis: currentBasis,
            viewConfigurationBasis: viewConfiguration.basis,
            formula: formulaLayout,
            formulaSelectionRects: formulaSelectionGeometry(for: formulaLayout),
            formulaCaretRect: formulaCaretGeometry(for: formulaLayout),
            curve: synchronizedCurve,
            axesGrid: (try? CanvasAxesGridDeriver.derive(
                viewport: viewConfiguration.viewport,
                sourceBasis: CanvasViewConfigurationBasis(
                    viewIdentity: viewConfiguration.basis.viewIdentity.rawValue,
                    revision: viewConfiguration.basis.revision
                ),
                policy: axesGridPolicy
            )) ?? frame.axesGrid,
            statusText: status,
            formulaFrameCompletionDelayMilliseconds: slowFormulaFrameEnabled ? 800 : 0
        )
        frame = next
        frameFreshness.setDesired(next.identity)
    }

    func setAxesGridTickSpacing(_ targetMajorSpacingPixels: Double) {
        let clamped = min(max(targetMajorSpacingPixels, 70), 120)
        guard let policy = try? CanvasAxesGridPolicy(targetMajorSpacingPixels: clamped) else { return }
        axesGridPolicy = policy
        installFrame(status: frame.statusText)
    }

    /// Reprojects cached screen-space geometry so curves follow axes during resampling.
    private static func reproject(_ curve: CanvasProjectedCurve, into viewport: CanvasCartesianViewport) throws -> CanvasProjectedCurve {
        guard curve.viewport != viewport else { return curve }
        let segments = try curve.paths.map { path -> CanvasCurveSegment in
            let screenPoints: [CanvasPoint]
            switch path {
            case .empty: screenPoints = []
            case .isolatedPoint(let point): screenPoints = [point]
            case .polyline(let points): screenPoints = points
            }
            return CanvasCurveSegment(points: try screenPoints.map(curve.viewport.unproject))
        }
        return try CanvasCurveProjector.project(CanvasCurvePresentation(
            sourceBasis: curve.sourceBasis,
            status: curve.status,
            segments: segments,
            diagnostics: curve.diagnostics,
            provenance: curve.provenance,
            viewport: viewport
        ))
    }

    private func formulaSelectionGeometry(for layout: CoreTextFormulaLayout?) -> [LayoutRect] {
        guard let layout, case .range(let selection) = host.selection else { return [] }
        return (try? layout.plan.selectionGeometry(
            for: selection, formula: host.currentEditingFormula, metrics: metrics, request: layoutRequest
        )) ?? []
    }

    private func formulaCaretGeometry(for layout: CoreTextFormulaLayout?) -> LayoutRect? {
        guard let layout, case .caret(let position) = host.selection else { return nil }
        return try? layout.plan.caretGeometry(
            for: position, formula: host.currentEditingFormula, metrics: metrics, request: layoutRequest
        )
    }

    private func selectWholeFormula() {
        let formula = host.currentEditingFormula
        guard let start = try? formula.position(at: FormulaAddress(location: .sequenceGap(0))),
              let end = try? formula.position(at: FormulaAddress(location: .sequenceGap(formula.content.count)) ) else { return }
        send(.selectionChange(.range(FormulaSelection(anchor: start, focus: end))))
    }

    private func setCaret(path: [FormulaPathComponent]) {
        guard let position = try? host.currentEditingFormula.position(
            at: FormulaAddress(path: path, location: .sequenceGap(0))
        ) else { return }
        send(.selectionChange(.caret(position)))
        resourceActivityObserver?(.authoringInput)
    }

    private static func label(for status: CanvasCurvePresentationStatus) -> String {
        switch status {
        case .current: "current"
        case .currentPartial: "currentPartial"
        case .samplingWithFallback: "samplingWithFallback"
        case .samplingWithoutFallback: "samplingWithoutFallback"
        case .failureWithFallback: "failureWithFallback"
        case .failureWithoutFallback: "failureWithoutFallback"
        case .noGraph: "noGraph"
        }
    }
}

/// Small product-style host proving the real FormulaUI and CanvasApple render path.
public struct PlaneRealtimePlotView: View {
    @StateObject private var model: PlaneRealtimePlotModel
    @Environment(\.colorScheme) private var colorScheme
    private let onResourceActivityChanged: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?

    public init() {
        self.init(model: try! PlaneRealtimePlotModel())
    }

    /// Mounts the feature with a model whose lifetime is owned by the composing App or host.
    public init(
        model: PlaneRealtimePlotModel,
        onResourceActivityChanged: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)? = nil
    ) {
        _model = StateObject(wrappedValue: model)
        self.onResourceActivityChanged = onResourceActivityChanged
    }

    public var body: some View {
        PlaneRealtimePlotRenderSurface(
            frame: model.frame,
            showsFormula: false,
            didAcceptPlane: model.acceptRenderInput,
            didCompletePlane: model.markPlaneFrameTransactionCompleted,
            didAcceptFormula: model.acceptFormulaRenderInput,
            didCompleteFormula: model.markFormulaFrameTransactionCompleted,
            didIntent: model.applyViewportIntent,
            didResize: model.resizeViewport,
            didChangeResourceActivity: { activity in
                if case .viewportGesture(let isActive) = activity {
                    model.setViewportGestureActive(isActive)
                }
                onResourceActivityChanged?(activity)
            }
        )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) {
                    Button(model.slowEvaluatorEnabled ? "normal evaluator" : "slow evaluator") { model.toggleSlowEvaluator() }
                    Button(model.slowFormulaFrameEnabled ? "normal Formula frame" : "delay Formula frame") {
                        model.setSlowFormulaFrameEnabled(!model.slowFormulaFrameEnabled)
                    }
                    Button("Delete function") { Task { await model.deleteFunction() } }
                    Text(model.frame.statusText).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Text(model.keyboardFeedback).font(.caption2).foregroundStyle(.secondary)
                    Text(model.timingSummary).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    Text("view targets \(model.viewportSamplingTargets) · superseded \(model.supersededViewportTargets)")
                        .font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
                .padding(12)
            }
            .overlay(alignment: .topTrailing) {
                if model.graphShowsRetainedDefinition {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text("Showing last valid curve")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .overlay {
                        Capsule().stroke(Color.orange.opacity(0.35), lineWidth: 1)
                    }
                    .padding(12)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Showing last valid curve")
                }
            }
            .overlay(alignment: .bottom) {
                PlaneRealtimePlotInputOverlay(
                    model: model,
                    panelMaterialStrength: activeKeyboardMaterialStrength,
                    formulaPreviewMaterialStrength: activeFormulaPreviewMaterialStrength
                )
            }
            .frame(minWidth: 900, minHeight: 650)
    }

    private var activeKeyboardMaterialStrength: Double {
        colorScheme == .dark ? 0.42 : 0.38
    }

    private var activeFormulaPreviewMaterialStrength: Double {
        colorScheme == .dark ? 0.33 : 0.26
    }
}

struct PlaneWorkspaceCurveLayer {
    let id: UUID
    let curve: CanvasProjectedCurve
    let color: CGColor
    let opacity: CGFloat
    var lineWidth: CGFloat = 2
    var dashPattern: [CGFloat] = []
}

struct PlaneRealtimePlotRenderSurface: NSViewRepresentable {
    let frame: PlaneRealtimePlotFrame
    let showsFormula: Bool
    let didAcceptPlane: (PlanePlotFrameIdentity) -> Bool
    let didCompletePlane: (PlanePlotFrameIdentity) -> Void
    let didAcceptFormula: (FormulaFrameIdentity) -> Bool
    let didCompleteFormula: (FormulaFrameIdentity) -> Void
    var didIntent: ((PlaneViewportIntent) -> Void)? = nil
    var didResize: ((CanvasSize) -> Void)? = nil
    var didFormulaPointer: ((CanvasPoint, CGSize, Bool) -> Void)? = nil
    var didFormulaArrow: ((FormulaPreviewArrow, Bool) -> Void)? = nil
    var workspaceLayers: [PlaneWorkspaceCurveLayer]? = nil
    var canvasBackgroundColor: CGColor = NSColor.white.cgColor
    var axesGridStyle: CanvasAxesGridStyle = PlotNSView.defaultAxesGridStyle
    var didSelectCurve: ((UUID) -> Void)? = nil
    var didTapCanvas: ((UUID?) -> Void)? = nil
    var didFormulaKey: ((NSEvent) -> Bool)? = nil
    var focusFormula = false
    var didChangeResourceActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)? = nil

    func makeNSView(context: Context) -> PlotNSView {
        let view = PlotNSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = showsFormula ? NSColor.clear.cgColor : canvasBackgroundColor
        view.frameSnapshot = frame
        view.showsFormula = showsFormula
        view.didAcceptPlane = didAcceptPlane
        view.didCompletePlane = didCompletePlane
        view.didAcceptFormula = didAcceptFormula
        view.didCompleteFormula = didCompleteFormula
        view.didIntent = didIntent
        view.didResize = didResize
        view.didFormulaPointer = didFormulaPointer
        view.didFormulaArrow = didFormulaArrow
        view.didChangeResourceActivity = didChangeResourceActivity
        view.workspaceLayers = workspaceLayers
        view.canvasBackgroundColor = canvasBackgroundColor
        view.axesGridStyle = axesGridStyle
        view.didSelectCurve = didSelectCurve
        view.didTapCanvas = didTapCanvas
        view.didFormulaKey = didFormulaKey
        view.focusFormula = focusFormula
        if showsFormula { _ = didAcceptFormula(frame.formulaFrameIdentity) }
        else { _ = didAcceptPlane(frame.identity) }
        return view
    }

    func updateNSView(_ nsView: PlotNSView, context: Context) {
        nsView.frameSnapshot = frame
        nsView.showsFormula = showsFormula
        nsView.canvasBackgroundColor = canvasBackgroundColor
        nsView.axesGridStyle = axesGridStyle
        nsView.layer?.backgroundColor = showsFormula ? NSColor.clear.cgColor : canvasBackgroundColor
        nsView.didAcceptPlane = didAcceptPlane
        nsView.didCompletePlane = didCompletePlane
        nsView.didAcceptFormula = didAcceptFormula
        nsView.didCompleteFormula = didCompleteFormula
        nsView.didIntent = didIntent
        nsView.didResize = didResize
        nsView.didFormulaPointer = didFormulaPointer
        nsView.didFormulaArrow = didFormulaArrow
        nsView.didChangeResourceActivity = didChangeResourceActivity
        nsView.workspaceLayers = workspaceLayers
        nsView.didSelectCurve = didSelectCurve
        nsView.didTapCanvas = didTapCanvas
        nsView.didFormulaKey = didFormulaKey
        nsView.focusFormula = focusFormula
        nsView.synchronizeFormulaKeyMonitor()
        if showsFormula { _ = didAcceptFormula(frame.formulaFrameIdentity) }
        else { _ = didAcceptPlane(frame.identity) }
        nsView.needsDisplay = true
    }
}

@MainActor
final class PlotNSView: NSView {
    var frameSnapshot: PlaneRealtimePlotFrame?
    var showsFormula = false
    var didAcceptPlane: ((PlanePlotFrameIdentity) -> Bool)?
    var didCompletePlane: ((PlanePlotFrameIdentity) -> Void)?
    var didAcceptFormula: ((FormulaFrameIdentity) -> Bool)?
    var didCompleteFormula: ((FormulaFrameIdentity) -> Void)?
    var didIntent: ((PlaneViewportIntent) -> Void)?
    var didResize: ((CanvasSize) -> Void)?
    var didFormulaPointer: ((CanvasPoint, CGSize, Bool) -> Void)?
    var didFormulaArrow: ((FormulaPreviewArrow, Bool) -> Void)?
    var workspaceLayers: [PlaneWorkspaceCurveLayer]?
    var didSelectCurve: ((UUID) -> Void)?
    var didTapCanvas: ((UUID?) -> Void)?
    private var draggedCanvas = false
    var didFormulaKey: ((NSEvent) -> Bool)?
    var focusFormula = false
    var didChangeResourceActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    private var formulaSelectionDragging = false
    private var formulaKeyMonitor: Any?
    private var wheelGestureActive = false
    private var wheelEndWorkItem: DispatchWorkItem?
    var canvasBackgroundColor: CGColor = NSColor.white.cgColor
    var axesGridStyle: CanvasAxesGridStyle = PlotNSView.defaultAxesGridStyle
    private let curveStyle = try! CanvasCurveStyle(color: CGColor(red: 0.13, green: 0.35, blue: 0.76, alpha: 1), lineWidth: 2, pointRadius: 2)
    static let defaultAxesGridStyle = CanvasAxesGridStyle(
        axisColor: CGColor(red: 0.28, green: 0.30, blue: 0.34, alpha: 1),
        gridColor: CGColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 1),
        labelColor: CGColor(red: 0.32, green: 0.34, blue: 0.38, alpha: 1),
        labelFont: CTFontCreateWithName("Helvetica" as CFString, 20, nil),
        showsPositiveAxisArrowheads: true
    )
    private let formulaRenderer = CoreGraphicsFormulaRenderer()
    private var previousDragPoint: NSPoint?
    private let interactionPolicy = PlaneViewportInteractionPolicy.productDefault
    private var gestureSession = PlaneViewportGestureSession()

    override var isOpaque: Bool { !showsFormula }
    override var acceptsFirstResponder: Bool { showsFormula }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        synchronizeFormulaKeyMonitor()
        if focusFormula, let window {
            Task { @MainActor [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        removeFormulaKeyMonitor()
        super.viewWillMove(toWindow: newWindow)
    }

    /// Formula editing is a scoped input session: key events in its window must keep
    /// reaching the formula even when a virtual keyboard control becomes first responder.
    func synchronizeFormulaKeyMonitor() {
        guard focusFormula, showsFormula, let window else {
            removeFormulaKeyMonitor()
            return
        }
        guard formulaKeyMonitor == nil else { return }
        formulaKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, let window,
                  self.focusFormula, self.showsFormula,
                  event.window === window else { return event }
            if let editor=window.firstResponder as? NSTextView,editor.isFieldEditor { return event }
            if self.didFormulaKey?(event) == true { return nil }
            guard let direction = FormulaPreviewArrow(keyCode: event.keyCode),
                  !event.modifierFlags.contains(.command),
                  !event.modifierFlags.contains(.option),
                  !event.modifierFlags.contains(.control) else { return event }
            self.didFormulaArrow?(direction, event.modifierFlags.contains(.shift))
            return nil
        }
    }

    private func removeFormulaKeyMonitor() {
        guard let formulaKeyMonitor else { return }
        NSEvent.removeMonitor(formulaKeyMonitor)
        self.formulaKeyMonitor = nil
    }

    override func layout() {
        super.layout()
        guard !showsFormula,
              bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? 1
        guard let size = try? CanvasSize(width: bounds.width * scale, height: bounds.height * scale) else { return }
        didResize?(size)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layout()
    }

    override func mouseDown(with event: NSEvent) {
        if showsFormula {
            window?.makeFirstResponder(self)
            formulaSelectionDragging = true
            didChangeResourceActivity?(.formulaSelection(isActive: true))
            didFormulaPointer?(formulaPoint(from: event.locationInWindow), bounds.size, false)
            return
        }
        draggedCanvas = false
        previousDragPoint = convert(event.locationInWindow, from: nil)
        receiveGesture(kind: .mouseDrag, phase: .began)
    }

    override func mouseDragged(with event: NSEvent) {
        if showsFormula, formulaSelectionDragging {
            didFormulaPointer?(formulaPoint(from: event.locationInWindow), bounds.size, true)
            return
        }
        guard !showsFormula, let previousDragPoint else { return super.mouseDragged(with: event) }
        let current = convert(event.locationInWindow, from: nil)
        let size = frameSnapshot.map { (workspaceLayers == nil ? $0.curve.viewport : $0.axesGrid.viewport).size }
        guard let size, bounds.width > 0, bounds.height > 0 else { return }
        let delta = CanvasPoint(
            x: (current.x - previousDragPoint.x) * size.width / bounds.width,
            y: -(current.y - previousDragPoint.y) * size.height / bounds.height
        )
        self.previousDragPoint = current
        draggedCanvas = true
        receiveGesture(kind: .mouseDrag, phase: .changed)
        didIntent?(.pan(source: .mouseDrag, screenDelta: delta))
    }

    override func mouseUp(with event: NSEvent) {
        if showsFormula {
            formulaSelectionDragging = false
            didChangeResourceActivity?(.formulaSelection(isActive: false))
            return
        }
        previousDragPoint = nil
        receiveGesture(kind: .mouseDrag, phase: .ended)
        if !draggedCanvas {
            let hit = viewportScreenPoint(from: event.locationInWindow).flatMap(workspaceCurve(at:))
            didTapCanvas?(hit)
            if let hit { didSelectCurve?(hit) }
        }
    }

    private func workspaceCurve(at point: CanvasPoint) -> UUID? {
        guard let workspaceLayers, let size = frameSnapshot?.axesGrid.viewport.size,
              bounds.width > 0, bounds.height > 0 else { return nil }
        let sx = bounds.width / size.width
        let sy = bounds.height / size.height
        func distance(_ a: CanvasPoint, _ b: CanvasPoint) -> Double {
            let x = (point.x - a.x) * sx
            let y = (point.y - a.y) * sy
            let dx = (b.x - a.x) * sx
            let dy = (b.y - a.y) * sy
            let length = dx * dx + dy * dy
            let t = length > 0 ? min(1, max(0, (x * dx + y * dy) / length)) : 0
            return hypot(x - t * dx, y - t * dy)
        }
        var nearest: UUID?
        var threshold = 7.0
        for layer in workspaceLayers.reversed() {
            for path in layer.curve.paths {
                switch path {
                case .empty: break
                case .isolatedPoint(let p):
                    let d = distance(p, p)
                    if d < threshold { threshold = d; nearest = layer.id }
                case .polyline(let points):
                    for (a, b) in zip(points, points.dropFirst()) {
                        let d = distance(a, b)
                        if d < threshold { threshold = d; nearest = layer.id }
                    }
                }
            }
        }
        return nearest
    }

    override func keyDown(with event: NSEvent) {
        if showsFormula, didFormulaKey?(event) == true { return }
        guard showsFormula, let direction = FormulaPreviewArrow(keyCode: event.keyCode) else {
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.command)
            || event.modifierFlags.contains(.option)
            || event.modifierFlags.contains(.control) {
            super.keyDown(with: event)
            return
        }
        didFormulaArrow?(direction, event.modifierFlags.contains(.shift))
    }

    override func scrollWheel(with event: NSEvent) {
        guard !showsFormula else { return super.scrollWheel(with: event) }
        let isPrecise = event.hasPreciseScrollingDeltas
        let kind: PlaneViewportInputKind = isPrecise ? .trackpadScroll : .mouseWheel
        if isPrecise {
            let phase: PlaneViewportGesturePhase
            if !event.momentumPhase.isEmpty {
                phase = gesturePhase(event.momentumPhase)
            } else if event.phase.contains(.ended) {
                // Finger lift can start momentum; keep that continuous scroll interaction alive.
                phase = .changed
            } else {
                phase = gesturePhase(event.phase)
            }
            receiveGesture(kind: kind, phase: phase)
        } else {
            if !wheelGestureActive {
                wheelGestureActive = true
                receiveGesture(kind: kind, phase: .began)
            } else {
                receiveGesture(kind: kind, phase: .changed)
            }
            wheelEndWorkItem?.cancel()
            let endItem = DispatchWorkItem { [weak self] in
                guard let self, self.wheelGestureActive else { return }
                self.wheelGestureActive = false
                self.receiveGesture(kind: .mouseWheel, phase: .ended)
            }
            wheelEndWorkItem = endItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: endItem)
        }
        let anchor = viewportScreenPoint(from: event.locationInWindow)
        let size = frameSnapshot.map { (workspaceLayers == nil ? $0.curve.viewport : $0.axesGrid.viewport).size }
        let pixelsPerPointX = bounds.width > 0 ? (size?.width ?? bounds.width) / bounds.width : 1
        let pixelsPerPointY = bounds.height > 0 ? (size?.height ?? bounds.height) / bounds.height : 1
        if let intent = interactionPolicy.scrollIntent(
            isPrecise: isPrecise,
            deltaX: Double(event.scrollingDeltaX) * pixelsPerPointX,
            deltaY: Double(event.scrollingDeltaY) * pixelsPerPointY,
            anchor: anchor ?? viewportCenter
        ) {
            didIntent?(intent)
        }
    }

    override func magnify(with event: NSEvent) {
        guard !showsFormula else { return super.magnify(with: event) }
        receiveGesture(kind: .trackpadMagnify, phase: gesturePhase(event.phase))
        if let intent = interactionPolicy.magnifyIntent(
            delta: Double(event.magnification),
            anchor: viewportScreenPoint(from: event.locationInWindow) ?? viewportCenter
        ) {
            didIntent?(intent)
        }
    }

    private var viewportCenter: CanvasPoint {
        let size = frameSnapshot.map { (workspaceLayers == nil ? $0.curve.viewport : $0.axesGrid.viewport).size }
        return CanvasPoint(x: size.map { $0.width / 2 } ?? 0, y: size.map { $0.height / 2 } ?? 0)
    }

    private func viewportScreenPoint(from windowPoint: NSPoint) -> CanvasPoint? {
        let local = convert(windowPoint, from: nil)
        guard let size = frameSnapshot.map({ (workspaceLayers == nil ? $0.curve.viewport : $0.axesGrid.viewport).size }),
              bounds.width > 0, bounds.height > 0,
              bounds.contains(local) else { return nil }
        return CanvasPoint(
            x: local.x * size.width / bounds.width,
            y: (bounds.height - local.y) * size.height / bounds.height
        )
    }

    private func gesturePhase(_ phase: NSEvent.Phase) -> PlaneViewportGesturePhase {
        if phase.contains(.cancelled) { return .cancelled }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.began) || phase.contains(.mayBegin) { return .began }
        return .changed
    }

    private func receiveGesture(kind: PlaneViewportInputKind, phase: PlaneViewportGesturePhase) {
        let wasActive = gestureSession.identity != nil
        gestureSession.receive(kind: kind, phase: phase)
        let isActive = gestureSession.identity != nil
        if wasActive != isActive {
            didChangeResourceActivity?(.viewportGesture(isActive: isActive))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let frameSnapshot, let context = NSGraphicsContext.current?.cgContext else { return }
        let accepted = showsFormula
            ? (didAcceptFormula?(frameSnapshot.formulaFrameIdentity) ?? false)
            : (didAcceptPlane?(frameSnapshot.identity) ?? false)
        if !accepted && showsFormula { return }
        if showsFormula {
            context.clear(bounds)
        } else {
            context.setFillColor(canvasBackgroundColor)
            context.fill(bounds)
        }
        if bounds.height > 120, !showsFormula {
            context.saveGState()
            let targetViewport = frameSnapshot.axesGrid.viewport
            let viewportSize = targetViewport.size
            context.scaleBy(x: bounds.width / viewportSize.width, y: bounds.height / viewportSize.height)
            CoreGraphicsAxesGridRenderer.draw(frameSnapshot.axesGrid, in: context, style: axesGridStyle)
            if let workspaceLayers {
                for layer in workspaceLayers {
                    guard let style = try? CanvasCurveStyle(
                        color: layer.color.copy(alpha: layer.opacity) ?? layer.color,
                        lineWidth: layer.lineWidth,
                        pointRadius: max(1.5, layer.lineWidth),
                        dashPattern: layer.dashPattern
                    ) else { continue }
                    drawCurve(layer.curve, targetViewport: targetViewport, in: context, style: style)
                }
            } else {
                drawCurve(frameSnapshot.curve, targetViewport: targetViewport, in: context, style: curveStyle)
            }
            context.restoreGState()
        }
        if showsFormula {
            drawFormulaPreview(frameSnapshot, in: context)
        }
        let identity = frameSnapshot.identity
        let formulaIdentity = frameSnapshot.formulaFrameIdentity
        let completionDelay = frameSnapshot.formulaFrameCompletionDelayMilliseconds
        let formulaSurface = showsFormula
        guard accepted else { return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                if formulaSurface {
                    if completionDelay > 0 {
                        try? await Task.sleep(nanoseconds: completionDelay * 1_000_000)
                    }
                    self?.didCompleteFormula?(formulaIdentity)
                } else {
                    self?.didCompletePlane?(identity)
                }
            }
        }
        CATransaction.commit()
    }

    private func drawCurve(
        _ curve: CanvasProjectedCurve,
        targetViewport: CanvasCartesianViewport,
        in context: CGContext,
        style: CanvasCurveStyle
    ) {
        let oldV = curve.viewport
        guard oldV != targetViewport else {
            CoreGraphicsCurveRenderer.draw(curve, in: context, style: style)
            return
        }
        let oldXSpan = oldV.xRange.upperBound - oldV.xRange.lowerBound
        let newXSpan = targetViewport.xRange.upperBound - targetViewport.xRange.lowerBound
        let oldYSpan = oldV.yRange.upperBound - oldV.yRange.lowerBound
        let newYSpan = targetViewport.yRange.upperBound - targetViewport.yRange.lowerBound
        guard oldXSpan > 0, newXSpan > 0, oldYSpan > 0, newYSpan > 0,
              oldV.size.width > 0, oldV.size.height > 0,
              targetViewport.size.width > 0, targetViewport.size.height > 0 else {
            CoreGraphicsCurveRenderer.draw(curve, in: context, style: style)
            return
        }
        let scaleX = (oldXSpan * targetViewport.size.width) / (newXSpan * oldV.size.width)
        let scaleY = (oldYSpan * targetViewport.size.height) / (newYSpan * oldV.size.height)
        let tx = ((oldV.xRange.lowerBound - targetViewport.xRange.lowerBound) / newXSpan) * targetViewport.size.width
        let ty = ((oldV.yRange.lowerBound - targetViewport.yRange.lowerBound) / newYSpan) * targetViewport.size.height
        let scaleAvg = max(0.05, sqrt(scaleX * scaleY))
        let compensatedStyle = (try? CanvasCurveStyle(
            color: style.color,
            lineWidth: style.lineWidth / scaleAvg,
            pointRadius: style.pointRadius / scaleAvg,
            dashPattern: style.dashPattern.map { $0 / scaleAvg }
        )) ?? style
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: CGSize(width: targetViewport.size.width, height: targetViewport.size.height)))
        context.translateBy(x: tx, y: ty)
        context.scaleBy(x: scaleX, y: scaleY)
        CoreGraphicsCurveRenderer.draw(curve, in: context, style: compensatedStyle)
        context.restoreGState()
    }

    private func drawFormulaPreview(_ frame: PlaneRealtimePlotFrame, in context: CGContext) {
        guard let formula = frame.formula else { return }
        guard let transform = FormulaPreviewCoordinateTransform(
            planBounds: formula.plan.bounds,
            viewSize: bounds.size
        ) else { return }
        context.saveGState()
        context.translateBy(x: transform.horizontalOrigin, y: transform.verticalOrigin)
        context.scaleBy(x: transform.scale, y: transform.scale)
        try? formulaRenderer.draw(
            plan: formula.plan, resources: formula.fontResources, in: context,
            style: formulaRenderStyle,
            selectionRects: frame.formulaSelectionRects,
            caretRect: frame.formulaCaretRect
        )
        context.restoreGState()
    }

    private func formulaPoint(from windowPoint: NSPoint) -> CanvasPoint {
        let local = convert(windowPoint, from: nil)
        return CanvasPoint(x: local.x, y: local.y)
    }

    private var formulaRenderStyle: FormulaRenderStyle {
        let ink = NSColor.labelColor.cgColor
        return FormulaRenderStyle(glyphColor: ink, ruleColor: ink, caretColor: ink)
    }
}

enum FormulaPreviewArrow {
    case left
    case right
    case up
    case down

    init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }
}

/// The exact transform shared by Formula preview drawing and pointer hit-testing.
struct FormulaPreviewCoordinateTransform {
    let planBounds: LayoutRect
    let scale: CGFloat
    let horizontalOrigin: CGFloat
    let verticalOrigin: CGFloat

    init?(planBounds: LayoutRect, viewSize: CGSize) {
        guard viewSize.width.isFinite, viewSize.height.isFinite,
              viewSize.width > 0, viewSize.height > 0,
              planBounds.size.width.isFinite, planBounds.size.width >= 0,
              planBounds.maxY.isFinite else { return nil }
        self.planBounds = planBounds
        scale = min(1, max(1, viewSize.width - 36) / max(1, planBounds.size.width))
        horizontalOrigin = 18
        let renderedHeight = CGFloat(planBounds.maxY) * scale
        verticalOrigin = max(18, (viewSize.height - renderedHeight) / 2)
    }

    func layoutPoint(from viewPoint: CGPoint) -> LayoutPoint? {
        guard viewPoint.x.isFinite, viewPoint.y.isFinite, scale > 0 else { return nil }
        let x = (viewPoint.x - horizontalOrigin) / scale
        let yFromBottom = (viewPoint.y - verticalOrigin) / scale
        let y = CGFloat(planBounds.maxY) - yFromBottom
        guard x.isFinite, y.isFinite else { return nil }
        return LayoutPoint(x: Double(x), y: Double(y))
    }

    func viewPoint(from point: LayoutPoint) -> CGPoint {
        CGPoint(
            x: horizontalOrigin + CGFloat(point.x) * scale,
            y: verticalOrigin + (CGFloat(planBounds.maxY) - CGFloat(point.y)) * scale
        )
    }
}

private extension PlaneFunctionCandidateStatus {
    var isIncomplete: Bool {
        switch self {
        case .noDefinition, .incomplete: true
        default: false
        }
    }
}

private extension AuthoringSelectionState {
    var caretPosition: FormulaPosition? {
        if case .caret(let position) = self { position } else { nil }
    }

    var rangeEndpoints: FormulaSelection? {
        if case .range(let selection) = self { selection } else { nil }
    }
}
#endif
