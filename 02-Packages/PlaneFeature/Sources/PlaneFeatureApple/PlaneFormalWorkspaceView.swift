#if canImport(SwiftUI) && canImport(AppKit)
import AppKit
import CanvasApple
import CanvasCore
import Combine
import DocumentModel
import Formula
import FormulaUI
import FormulaUIApple
import MathKeyboard
import MathKeyboardApple
import PlaneFeature
import PlaneRegionLab
import ProductUIApple
import Sampling
import SwiftUI
import UniformTypeIdentifiers

enum PlaneCurveLineStyle: String, CaseIterable, Identifiable {
    case solid
    case dashed
    case dotted
    case dashDot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .solid: "实线"
        case .dashed: "虚线"
        case .dotted: "点线"
        case .dashDot: "点划线"
        }
    }

    var dashPattern: [CGFloat] {
        switch self {
        case .solid: []
        case .dashed: [8, 5]
        case .dotted: [2, 4]
        case .dashDot: [10, 4, 2, 4]
        }
    }
}

enum PlaneCanvasKind: String, CaseIterable, Identifiable {
    case cartesian
    case axesOnly
    case clean

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cartesian: "网格坐标"
        case .axesOnly: "仅坐标轴"
        case .clean: "纯净画布"
        }
    }
}

enum PlaneCanvasBackgroundPreset: String, CaseIterable, Identifiable {
    case automatic
    case white
    case paper
    case mist
    case midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "跟随外观"
        case .white: "纯白"
        case .paper: "暖纸"
        case .mist: "浅灰"
        case .midnight: "深色"
        }
    }

    func color(isDark: Bool) -> CGColor {
        switch self {
        case .automatic: CalculatorCanvasPalette.background(isDark: isDark).cgColor
        case .white: CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        case .paper: CGColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
        case .mist: CGColor(red: 0.95, green: 0.96, blue: 0.97, alpha: 1)
        case .midnight: CGColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
        }
    }
}

extension PlaneCurveAuthoringMode {
    var workspaceTitle: String {
        switch self {
        case .explicit: "显函数"
        case .parametric: "参数方程"
        case .polar: "极坐标"
        }
    }
}

/// File picker contract for Plane works. The suffix is independent of the archive encoding.
enum PlaneWorkspaceFiles {
    static let documentType = UTType(exportedAs: "org.emathica.document", conformingTo: .data)
    static let defaultFilename = "Plane.emathica"
    static let readableTypes: [UTType] = [documentType]

    enum FileError: LocalizedError {
        case invalidExtension
        var errorDescription: String? { "Plane 作品必须使用 .emathica 后缀。" }
    }

    private static func validateExtension(_ url: URL) throws {
        guard url.pathExtension.lowercased() == "emathica" else { throw FileError.invalidExtension }
    }

    @MainActor
    static func configureSavePanel(_ panel: NSSavePanel) {
        panel.allowedContentTypes = [documentType]
        panel.allowsOtherFileTypes = false
        panel.nameFieldStringValue = defaultFilename
        panel.isExtensionHidden = false
    }

    @MainActor
    static func configureOpenPanel(_ panel: NSOpenPanel) {
        panel.allowedContentTypes = readableTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
    }

    static func write(_ archive: PlaneWorkspaceArchive, to url: URL) throws {
        try validateExtension(url)
        try JSONEncoder().encode(archive).write(to:url,options:.atomic)
    }

    static func read(from url: URL) throws -> PlaneWorkspaceArchive {
        try validateExtension(url)
        return try JSONDecoder().decode(PlaneWorkspaceArchive.self,from:Data(contentsOf:url))
    }
}

struct PlaneWorkspaceArchive: Codable {
    var version: Int = 1
    var viewport: PlaneWorkspaceViewportArchive
    var selectedCurveID: UUID
    var curves: [PlaneWorkspaceCurveArchive]
    var sliders: [PlaneWorkspaceSlider]? = nil
    var geometryDocumentID: UUID? = nil
    var geometryRevision: UInt64? = nil
    var geometryPartitions: [PlaneWorkspacePartitionArchive]? = nil
}

public enum PlaneSliderPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pingPong
    case onceForward
    case continuousForward
    case onceBackward
    case continuousBackward

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .onceForward: "单次增加"
        case .pingPong: "往复"
        case .continuousForward: "持续增加"
        case .onceBackward: "单次递减"
        case .continuousBackward: "持续递减"
        }
    }

    public var systemImage: String {
        switch self {
        case .onceForward: "arrow.right"
        case .pingPong: "arrow.triangle.2.circlepath"
        case .continuousForward: "chevron.right.2"
        case .onceBackward: "arrow.left"
        case .continuousBackward: "chevron.left.2"
        }
    }

    public var next: PlaneSliderPlaybackMode {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .pingPong }
        return all[(idx + 1) % all.count]
    }
}

public struct PlaneWorkspaceSlider: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var value: Double
    public var lowerBound: Double
    public var upperBound: Double
    public var step: Double?
    public var snapsToStep: Bool = true
    public var playbackMode: PlaneSliderPlaybackMode = .pingPong
    public var isVisible: Bool = true
    public var group: String? = nil
    public var colorRed: Double? = nil
    public var colorGreen: Double? = nil
    public var colorBlue: Double? = nil
    public var isPlaying: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, value, lowerBound, upperBound, step, snapsToStep, playbackMode, isVisible, group, colorRed, colorGreen, colorBlue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        value = try c.decode(Double.self, forKey: .value)
        lowerBound = try c.decode(Double.self, forKey: .lowerBound)
        upperBound = try c.decode(Double.self, forKey: .upperBound)
        step = try c.decodeIfPresent(Double.self, forKey: .step)
        snapsToStep = try c.decodeIfPresent(Bool.self, forKey: .snapsToStep) ?? true
        playbackMode = try c.decodeIfPresent(PlaneSliderPlaybackMode.self, forKey: .playbackMode) ?? .pingPong
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        group = try c.decodeIfPresent(String.self, forKey: .group)
        colorRed = try c.decodeIfPresent(Double.self, forKey: .colorRed)
        colorGreen = try c.decodeIfPresent(Double.self, forKey: .colorGreen)
        colorBlue = try c.decodeIfPresent(Double.self, forKey: .colorBlue)
        isPlaying = false
    }

    public init(
        id: UUID = UUID(),
        name: String,
        value: Double = 1.0,
        lowerBound: Double = -10.0,
        upperBound: Double = 10.0,
        step: Double? = nil,
        snapsToStep: Bool = true,
        playbackMode: PlaneSliderPlaybackMode = .pingPong,
        isVisible: Bool = true,
        group: String? = nil,
        color: CGColor? = nil,
        isPlaying: Bool = false
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.step = step
        self.snapsToStep = snapsToStep
        self.playbackMode = playbackMode
        self.isVisible = isVisible
        self.group = group
        if let color,
           let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = color.converted(to: srgb, intent: .defaultIntent, options: nil),
           let comps = converted.components, comps.count >= 3 {
            self.colorRed = Double(comps[0])
            self.colorGreen = Double(comps[1])
            self.colorBlue = Double(comps[2])
        }
        self.isPlaying = isPlaying
    }

    var cgColor: CGColor {
        if let r = colorRed, let g = colorGreen, let b = colorBlue {
            return CGColor(red: r, green: g, blue: b, alpha: 1)
        }
        return CGColor(red: 0.13, green: 0.35, blue: 0.76, alpha: 1)
    }
}

@MainActor
extension PlaneWorkspaceArchive {
    func makeGeometrySession() throws -> PlaneGeometryDocumentArchiveSession {
        guard let documentID = geometryDocumentID,
              let revision = geometryRevision,
              let partitions = geometryPartitions else {
            if geometryDocumentID == nil && geometryRevision == nil && geometryPartitions == nil {
                return try PlaneGeometryWorkspaceView.makeEmptySession()
            }
            throw PlaneWorkspaceArchiveError.invalidArchive
        }
        let payloads = partitions.map {
            DocumentPartitionPayload(
                identifier: $0.identifier,
                contentType: $0.contentType,
                version: $0.version,
                bytes: Array($0.payload)
            )
        }
        let snapshot = DocumentSnapshot(
            documentID: DocumentID(rawValue: documentID),
            revision: DocumentRevision(rawValue: revision),
            content: payloads
        )
        return try PlaneGeometryDocumentArchiveAdmission.open(snapshot).installEditable()
    }
}

struct PlaneWorkspacePartitionArchive: Codable {
    var identifier: String
    var contentType: String
    var version: UInt32
    var payload: Data
}

struct PlaneWorkspaceViewportArchive: Codable {
    var xLower: Double
    var xUpper: Double
    var yLower: Double
    var yUpper: Double
}

struct PlaneWorkspaceCurveArchive: Codable, Identifiable {
    var id: UUID
    var name: String?
    var mode: String
    var isVisible: Bool
    var formulas: [String: Formula]
    var parameterLower: Double?
    var parameterUpper: Double?
    var group: String? = nil
}

enum PlaneCanvasTool: String {
    case select
    case pan
}

enum PlaneWorkspaceArchiveError: LocalizedError {
    case invalidArchive
    case missingFormula
    case activeFormulaDraft

    var errorDescription: String? {
        return switch self {
        case .invalidArchive: "平面作品文件无效。"
        case .missingFormula: "平面作品缺少已提交公式。"
        case .activeFormulaDraft: "请先确认或取消当前公式，再打开或恢复作品。"
        }
    }
}

public enum PlaneWorkspaceDraftCommitRequestOutcome: Equatable {
    case committed
    case waitingForPreview
    case notReady
}

/// Owns the in-memory row order, visibility, selection and shared viewport for one App session.
@MainActor
public final class PlaneWorkspaceModel: ObservableObject {
    struct Row: Identifiable {
        let plot: PlaneRealtimePlotModel
        var color: CGColor
        var name: String?
        var isVisible = true
        var lineWidth: CGFloat = 2.0
        var lineStyle: PlaneCurveLineStyle = .solid
        var lineOpacity: CGFloat = 1.0
        var group: String? = nil
        var id: UUID { plot.workspaceObjectID }
        @MainActor var isRegion: Bool { plot.workspaceRegion != nil }
        @MainActor var hasCommittedObject: Bool { isRegion || plot.workspaceHasPiecewiseCurve || plot.host.functionDefinitionBasis != nil }
    }

    @Published private(set) var rows: [Row]
    @Published private(set) var sliders: [PlaneWorkspaceSlider] = []
    @Published private(set) var selectedID: UUID
    @Published private(set) var inspectedCurveID: UUID? = nil
    @Published private(set) var inspectedSliderID: UUID? = nil
    @Published private(set) var notice: String?
    @Published private(set) var canvasTool: PlaneCanvasTool = .pan
    @Published private(set) var samplingInspectionMarkerSet: PlaneSamplingInspectionMarkerSet?
    @Published var canvasKind: PlaneCanvasKind = .cartesian
    @Published var showsAxes: Bool = true
    @Published var showsGrid: Bool = true
    @Published var showsTickLabels: Bool = true
    @Published var tickSpacing: Double = 120
    @Published var canvasBackgroundPreset: PlaneCanvasBackgroundPreset? = .automatic
    @Published var canvasBackgroundColor: CGColor = PlaneCanvasBackgroundPreset.white.color(isDark: false)
    @Published var keyboardHandedness: MathKeyboardHandedness = .right
    let keyboardDiagnostics = PlaneKeyboardDiagnostics(
        enabled: Bundle.main.bundleIdentifier == "cc.nightcreek.eMathica.collectionlab.keytrace.v10"
    )
    var keyboardLoggingEnabled:Bool { keyboardDiagnostics.enabled }
    func toggleKeyboardLogging() {
        objectWillChange.send()
        keyboardDiagnostics.enabled.toggle()
    }
    func clearKeyboardLogging() {
        keyboardDiagnostics.clear()
    }
    func exportKeyboardLogging() {
        do {
            let data=try keyboardDiagnostics.dataForExport()
            let panel=NSSavePanel()
            panel.allowedContentTypes=[.json]
            panel.nameFieldStringValue="eMathica-键盘诊断.json"
            panel.begin { response in
                guard response == .OK,let url=panel.url else { return }
                do { try data.write(to:url,options:.atomic) }
                catch { NSAlert(error:error).runModal() }
            }
        } catch { NSAlert(error:error).runModal() }
    }

    private let activity: WorkspaceActivity
    private var frameObservers: [AnyCancellable] = []
    private var playbackClockTask: Task<Void, Never>?
    private var playbackDirections: [UUID: Double] = [:]
    private var isClosing = false

    var objectRows: [Row] { rows.filter(\.hasCommittedObject) }

    var selectedPlot: PlaneRealtimePlotModel {
        rows.first(where: { $0.id == selectedID })!.plot
    }

    public var selectedSamplingState: PlaneFunctionSamplingState { selectedPlot.samplingState }
    public var hasActiveFormulaDraft: Bool { selectedPlot.isEditingWorkspaceFormula }

    /// Forwards a keyboard intent from a host-owned outer math keyboard (such as Notebook).
    public func receiveExternalKeyboardIntent(_ intent: MathKeyboardIntent) {
        if !selectedPlot.isEditingWorkspaceFormula {
            selectedPlot.beginWorkspaceDraft()
        }
        selectedPlot.receiveKeyboardIntent(intent)
    }

    @discardableResult
    public func commitExternalFormulaDraft() -> Bool {
        selectedPlot.commitWorkspaceDraft(queueIfSampling: true)
    }

    public func cancelExternalFormulaDraft() {
        selectedPlot.cancelWorkspaceDraft()
    }

    public var currentSamplingInspectionMarkerSet: PlaneSamplingInspectionMarkerSet? {
        guard let set = samplingInspectionMarkerSet,
              selectedPlot.activeSamplingTicket?.generationIdentity == set.samplingGenerationIdentity,
              selectedPlot.activeSamplingTicket?.functionDefinitionBasis == set.functionDefinitionBasis,
              selectedPlot.viewConfiguration.basis == set.viewConfigurationBasis,
              selectedPlot.frame.curve.sourceBasis?.requestIdentity == set.samplingGenerationIdentity else {
            return nil
        }
        return set
    }

    public init(
        onActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)? = nil
    ) throws {
        let activity = WorkspaceActivity(observer: onActivity)
        let id = UUID()
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: -3.58, upperBound: 3.58),
            yRange: try CanvasRange(lowerBound: -2, upperBound: 2),
            size: try CanvasSize(width: 860, height: 480)
        )
        let plot = try PlaneRealtimePlotModel(
            workspaceID: id, configuration: PlaneViewportConfiguration(viewport: viewport),
            resourceActivityObserver: activity.handler(for: id)
        )
        self.activity = activity
        self.rows = [Row(plot: plot, color: Self.palette[0], name: nil)]
        self.selectedID = id
        observe(plot)
    }

    func add(_ mode: PlaneCurveAuthoringMode) {
        guard !isClosing, canLeaveCurrentDraft(then: { [weak self] in self?.add(mode) }) else { return }
        let configuration = selectedPlot.viewConfiguration
        rows.removeAll { !$0.hasCommittedObject }
        let id = UUID()
        do {
            let plot = try PlaneRealtimePlotModel(
                workspaceID: id, mode: mode, configuration: configuration,
                initialSliders: sliders.map { ($0.name, $0.value) },
                resourceActivityObserver: activity.handler(for: id)
            )
            rows.append(Row(plot: plot, color: Self.palette[rows.count % Self.palette.count], name: nil))
            observe(plot)
            selectedID = id
            inspectedCurveID = id
            plot.beginWorkspaceDraft()
        } catch {
            activity.receive(.sampling(isActive: false), from: id)
            notice = "无法创建曲线"
        }
    }

    func selectMode(_ mode: PlaneCurveAuthoringMode) {
        if let row = rows.first(where: { $0.plot.curveAuthoringMode == mode }) {
            select(row.id)
        } else {
            add(mode)
        }
    }

    func select(
        _ id: UUID,
        component: PlaneCurveAuthoringComponent? = nil,
        beginsEditing: Bool = true
    ) {
        guard !isClosing, let row = rows.first(where: { $0.id == id }) else { return }
        if id != selectedID {
            guard canLeaveCurrentDraft(then: { [weak self] in
                self?.select(id, component: component, beginsEditing: beginsEditing)
            }) else { return }
            selectedID = id
            samplingInspectionMarkerSet = nil
        }
        inspectedCurveID = id
        if let component, component != row.plot.activeAuthoringComponent {
            row.plot.selectCurveAuthoringComponent(component)
            guard row.plot.activeAuthoringComponent == component else { return }
        }
        notice = nil
        if beginsEditing { row.plot.beginWorkspaceDraft(presentsWholeParametric: component == nil) }
    }

    func toggleVisibility(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].isVisible.toggle()
    }

    private static let sliderNameCandidates = ["a", "b", "c", "k", "m", "n", "r", "p", "q", "s", "u", "v", "w", "z"]

    private var complexModulusUsesZ: Bool {
        rows.contains { $0.plot.workspaceRegion?.isComplexMagnitude == true ||
            $0.plot.workspaceDraftRegion?.isComplexMagnitude == true }
    }

    @discardableResult
    public func addSlider(
        name: String? = nil,
        value: Double = 1.0,
        lowerBound: Double = -10.0,
        upperBound: Double = 10.0,
        step: Double? = nil
    ) -> UUID? {
        guard !isClosing else { return nil }
        let reservesZ = complexModulusUsesZ
        if name == "z", reservesZ {
            notice = "复模集合已使用 z，请给滑动条换个名字。"
            return nil
        }
        let used = Set(sliders.map(\.name)).union(reservesZ ? ["z"] : [])
        let resolvedName: String
        if let name, !name.isEmpty, !used.contains(name) {
            resolvedName = name
        } else if let candidate = Self.sliderNameCandidates.first(where: { !used.contains($0) }) {
            resolvedName = candidate
        } else {
            return nil
        }
        let lower = min(lowerBound, upperBound - 1e-6)
        let upper = max(upperBound, lower + 1e-6)
        let clamped = min(max(value, lower), upper)
        let sliderColor = Self.palette[(rows.count + sliders.count) % Self.palette.count]
        let slider = PlaneWorkspaceSlider(
            name: resolvedName,
            value: clamped,
            lowerBound: lower,
            upperBound: upper,
            step: step,
            color: sliderColor
        )
        sliders.append(slider)
        syncSlidersToPlots()
        return slider.id
    }

    public func removeSlider(_ id: UUID) {
        playbackDirections[id] = nil
        if inspectedSliderID == id { inspectedSliderID = nil }
        sliders.removeAll { $0.id == id }
        if !sliders.contains(where: \.isPlaying) {
            playbackClockTask?.cancel()
            playbackClockTask = nil
        }
        syncSlidersToPlots()
    }

    public func toggleSliderVisibility(_ id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        sliders[index].isVisible.toggle()
        if !sliders[index].isVisible, sliders[index].isPlaying {
            toggleSliderPlayback(id)
        }
    }

    public func setSliderColor(_ color: CGColor, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }),
              let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: srgb, intent: .defaultIntent, options: nil),
              let comps = converted.components, comps.count >= 3 else { return }
        sliders[index].colorRed = Double(comps[0])
        sliders[index].colorGreen = Double(comps[1])
        sliders[index].colorBlue = Double(comps[2])
    }

    public func renameSlider(_ newName: String, for id: UUID) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "z", complexModulusUsesZ {
            notice = "复模集合已使用 z，请给滑动条换个名字。"
            return
        }
        guard !trimmed.isEmpty,
              !["x", "y", "t", "θ"].contains(trimmed),
              !sliders.contains(where: { $0.id != id && $0.name == trimmed }),
              let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        guard sliders[index].name != trimmed else { return }
        sliders[index].name = trimmed
        syncSlidersToPlots()
    }

    public func setSliderStep(_ step: Double?, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        if let step, step.isFinite, step > 0 {
            sliders[index].step = step
        } else {
            sliders[index].step = nil
        }
    }

    public func setSliderGroup(_ group: String?, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = group?.trimmingCharacters(in: .whitespacesAndNewlines)
        sliders[index].group = (trimmed?.isEmpty == true) ? nil : trimmed
    }

    public func moveSlider(_ id: UUID, offset: Int) {
        guard let pos = sliders.firstIndex(where: { $0.id == id }) else { return }
        let targetPos = pos + offset
        guard targetPos >= 0, targetPos < sliders.count else { return }
        sliders.swapAt(pos, targetPos)
    }

    public func setSliderValue(_ value: Double, for id: UUID, isInteractive: Bool = false) {
        guard let index = sliders.firstIndex(where: { $0.id == id }), value.isFinite else { return }
        var slider = sliders[index]
        var clamped = min(max(value, slider.lowerBound), slider.upperBound)
        if slider.snapsToStep, let step = slider.step, step > 0 {
            clamped = slider.lowerBound + ((clamped - slider.lowerBound) / step).rounded() * step
            clamped = min(max(clamped, slider.lowerBound), slider.upperBound)
        }
        guard slider.value != clamped else { return }
        slider.value = clamped
        sliders[index] = slider
        syncSlidersToPlots(isInteractive: isInteractive)
    }

    public func settleSliders() {
        for row in rows {
            row.plot.settleSliderSampling()
        }
    }

    public func setSliderPlaybackMode(_ mode: PlaneSliderPlaybackMode, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        sliders[index].playbackMode = mode
    }

    public func cycleSliderPlaybackMode(_ id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        sliders[index].playbackMode = sliders[index].playbackMode.next
    }

    public func setSliderSnapsToStep(_ snaps: Bool, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        sliders[index].snapsToStep = snaps
    }

    public func setSliderBounds(lower: Double, upper: Double, for id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }),
              lower.isFinite, upper.isFinite, upper > lower else { return }
        sliders[index].lowerBound = lower
        sliders[index].upperBound = upper
        let clamped = min(max(sliders[index].value, lower), upper)
        if sliders[index].value != clamped {
            sliders[index].value = clamped
            syncSlidersToPlots()
        }
    }

    public func toggleSliderPlayback(_ id: UUID) {
        guard let index = sliders.firstIndex(where: { $0.id == id }) else { return }
        sliders[index].isPlaying.toggle()
        if sliders[index].isPlaying {
            let mode = sliders[index].playbackMode
            if mode == .onceForward, sliders[index].value >= sliders[index].upperBound - 1e-9 {
                setSliderValue(sliders[index].lowerBound, for: id, isInteractive: true)
            } else if mode == .onceBackward, sliders[index].value <= sliders[index].lowerBound + 1e-9 {
                setSliderValue(sliders[index].upperBound, for: id, isInteractive: true)
            }
            playbackDirections[id] = playbackDirections[id] ?? 1.0
            ensurePlaybackClockRunning()
        } else {
            playbackDirections[id] = nil
            if !sliders.contains(where: \.isPlaying) {
                playbackClockTask?.cancel()
                playbackClockTask = nil
                settleSliders()
            }
        }
    }

    private func ensurePlaybackClockRunning() {
        guard playbackClockTask == nil else { return }
        playbackClockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 33_000_000)
                guard let self, !self.isClosing, self.sliders.contains(where: \.isPlaying) else { break }
                self.advancePlayingSlidersBatch()
                let waitDeadline = ProcessInfo.processInfo.systemUptime + 0.15
                while !Task.isCancelled,
                      ProcessInfo.processInfo.systemUptime < waitDeadline,
                      self.rows.contains(where: { $0.plot.isSliderResamplingBusy }) {
                    try? await Task.sleep(nanoseconds: 5_000_000)
                }
            }
            self?.playbackClockTask = nil
            self?.settleSliders()
        }
    }

    private func advancePlayingSlidersBatch() {
        var didChange = false
        for index in sliders.indices where sliders[index].isPlaying {
            var s = sliders[index]
            let span = max(1e-6, s.upperBound - s.lowerBound)
            let stepDelta = span / 120.0
            var next = s.value
            switch s.playbackMode {
            case .onceForward:
                next = s.value + stepDelta
                if next >= s.upperBound {
                    next = s.upperBound
                    s.isPlaying = false
                }
            case .continuousForward:
                next = s.value + stepDelta
                if next > s.upperBound { next = s.lowerBound }
            case .onceBackward:
                next = s.value - stepDelta
                if next <= s.lowerBound {
                    next = s.lowerBound
                    s.isPlaying = false
                }
            case .continuousBackward:
                next = s.value - stepDelta
                if next < s.lowerBound { next = s.upperBound }
            case .pingPong:
                var dir = playbackDirections[s.id] ?? 1.0
                next = s.value + stepDelta * dir
                if next >= s.upperBound {
                    next = s.upperBound
                    dir = -1.0
                } else if next <= s.lowerBound {
                    next = s.lowerBound
                    dir = 1.0
                }
                playbackDirections[s.id] = dir
            }
            var clamped = min(max(next, s.lowerBound), s.upperBound)
            if s.snapsToStep, let step = s.step, step > 0 {
                clamped = s.lowerBound + ((clamped - s.lowerBound) / step).rounded() * step
                clamped = min(max(clamped, s.lowerBound), s.upperBound)
            }
            if s.value != clamped || s.isPlaying != sliders[index].isPlaying {
                s.value = clamped
                sliders[index] = s
                didChange = true
            }
        }
        if didChange {
            syncSlidersToPlots(isInteractive: true)
        }
    }

    private func syncSlidersToPlots(isInteractive: Bool = false) {
        let pairs = sliders.map { ($0.name, $0.value) }
        for row in rows {
            row.plot.syncSliders(pairs, isInteractive: isInteractive)
        }
    }

    var inspectedRow: Row? {
        inspectedCurveID.flatMap { id in rows.first(where: { $0.id == id }) }
    }

    var inspectedSlider: PlaneWorkspaceSlider? {
        inspectedSliderID.flatMap { id in sliders.first(where: { $0.id == id }) }
    }

    func resolvedCanvasBackground(isDark: Bool) -> CGColor {
        canvasBackgroundPreset?.color(isDark: isDark) ?? canvasBackgroundColor
    }

    static func isDarkCanvas(_ background: CGColor) -> Bool {
        guard let srgb = background.converted(
            to: CGColorSpace(name: CGColorSpace.sRGB)!,
            intent: .defaultIntent,
            options: nil
        ), let c = srgb.components, c.count >= 3 else {
            return false
        }
        let luminance = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        return luminance < 0.45
    }

    func axesGridStyle(for background: CGColor) -> CanvasAxesGridStyle {
        let dark = Self.isDarkCanvas(background)
        return CanvasAxesGridStyle(
            axisColor: dark
                ? CGColor(red: 0.72, green: 0.75, blue: 0.80, alpha: 1)
                : CGColor(red: 0.28, green: 0.30, blue: 0.34, alpha: 1),
            gridColor: dark
                ? CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 1)
                : CGColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 1),
            labelColor: dark
                ? CGColor(red: 0.78, green: 0.80, blue: 0.85, alpha: 1)
                : CGColor(red: 0.32, green: 0.34, blue: 0.38, alpha: 1),
            labelFont: CTFontCreateWithName("Helvetica" as CFString, 20, nil),
            showsPositiveAxisArrowheads: true,
            showsAxes: showsAxes,
            showsGrid: showsGrid,
            showsTickLabels: showsTickLabels
        )
    }

    func inspectCurve(_ id: UUID?) {
        inspectedCurveID = id
        if id != nil { inspectedSliderID = nil }
    }

    func inspectSlider(_ id: UUID?) {
        inspectedSliderID = id
        if id != nil { inspectedCurveID = nil }
    }

    func renameCurve(_ newName: String, for id: UUID) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].name = trimmed
    }

    func setCurveGroup(_ group: String?, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = group?.trimmingCharacters(in: .whitespacesAndNewlines)
        rows[index].group = (trimmed?.isEmpty == true) ? nil : trimmed
    }

    func moveCurve(_ id: UUID, offset: Int) {
        let namedIndices = rows.indices.filter { rows[$0].hasCommittedObject }
        guard let pos = namedIndices.firstIndex(where: { rows[$0].id == id }) else { return }
        let targetPos = pos + offset
        guard targetPos >= 0, targetPos < namedIndices.count else { return }
        rows.swapAt(namedIndices[pos], namedIndices[targetPos])
    }

    func setCanvasKind(_ kind: PlaneCanvasKind) {
        canvasKind = kind
        switch kind {
        case .cartesian:
            showsAxes = true
            showsGrid = true
            showsTickLabels = true
        case .axesOnly:
            showsAxes = true
            showsGrid = false
            showsTickLabels = true
        case .clean:
            showsAxes = false
            showsGrid = false
            showsTickLabels = false
        }
    }

    func setShowsAxes(_ value: Bool) {
        showsAxes = value
        syncCanvasKind()
    }

    func setShowsGrid(_ value: Bool) {
        showsGrid = value
        syncCanvasKind()
    }

    func setShowsTickLabels(_ value: Bool) {
        showsTickLabels = value
    }

    private func syncCanvasKind() {
        if !showsAxes && !showsGrid {
            canvasKind = .clean
        } else if showsAxes && !showsGrid {
            canvasKind = .axesOnly
        } else {
            canvasKind = .cartesian
        }
    }

    func setTickSpacing(_ value: Double) {
        let clamped = min(max(value, 70), 120)
        tickSpacing = clamped
        for row in rows {
            row.plot.setAxesGridTickSpacing(clamped)
        }
    }

    func selectCanvasBackgroundPreset(_ preset: PlaneCanvasBackgroundPreset) {
        canvasBackgroundPreset = preset
        canvasBackgroundColor = preset.color(isDark: false)
    }

    func setCustomCanvasBackgroundColor(_ color: CGColor) {
        canvasBackgroundPreset = nil
        canvasBackgroundColor = color
    }

    func setCurveColor(_ color: CGColor, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].color = color
    }

    func setCurveLineStyle(_ style: PlaneCurveLineStyle, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].lineStyle = style
    }

    func setCurveLineWidth(_ width: CGFloat, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].lineWidth = min(max(width, 1), 10)
    }

    func setCurveOpacity(_ opacity: CGFloat, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].lineOpacity = min(max(opacity, 0.1), 1)
    }

    public func clearSamplingInspectionMarkers() { samplingInspectionMarkerSet = nil }

    public func inspectSelectedSampling(maximumEvents: Int = 4_096) async -> PlaneSamplingInspectionSnapshot {
        samplingInspectionMarkerSet = nil
        return await selectedPlot.inspectCurrentSampling(maximumEvents: maximumEvents)
    }

    @discardableResult
    public func acceptSamplingInspectionMarkers(_ markerSet: PlaneSamplingInspectionMarkerSet) -> Bool {
        guard selectedPlot.activeSamplingTicket?.generationIdentity == markerSet.samplingGenerationIdentity,
              selectedPlot.activeSamplingTicket?.functionDefinitionBasis == markerSet.functionDefinitionBasis,
              selectedPlot.viewConfiguration.basis == markerSet.viewConfigurationBasis,
              selectedPlot.frame.curve.sourceBasis?.requestIdentity == markerSet.samplingGenerationIdentity else {
            return false
        }
        let stateTicket: PlaneFunctionSamplingTicket?
        switch selectedPlot.samplingState {
        case .acceptedCurrentResult(let ticket, _), .acceptedCurrentPartialResult(let ticket, _):
            stateTicket = ticket
        case .noDefinition, .samplingCurrentDefinition, .currentDefinitionSamplingFailure:
            stateTicket = nil
        }
        guard stateTicket?.generationIdentity == markerSet.samplingGenerationIdentity else { return false }
        samplingInspectionMarkerSet = markerSet
        return true
    }

    func makeArchive(geometrySession: PlaneGeometryDocumentArchiveSession? = nil) throws -> PlaneWorkspaceArchive {
        let viewport = selectedPlot.viewConfiguration.viewport
        let registeredRows = objectRows
        let curves = try registeredRows.map { row -> PlaneWorkspaceCurveArchive in
            var formulas: [String: Formula] = [:]
            for component in row.plot.workspaceComponents {
                guard let formula = row.plot.committedNotation(for: component) else {
                    throw PlaneWorkspaceArchiveError.missingFormula
                }
                formulas[component.rawValue] = component == .explicitFunction
                    ? try PlaneRealtimePlotModel.archivedComparison(formula) : formula
            }
            let parameterDomain = row.plot.workspaceParameterDomain
            return PlaneWorkspaceCurveArchive(
                id: row.id,
                name: row.name,
                mode: row.plot.curveAuthoringMode.rawValue,
                isVisible: row.isVisible,
                formulas: formulas,
                parameterLower: parameterDomain?.lowerBound,
                parameterUpper: parameterDomain?.upperBound,
                group: row.group
            )
        }
        let geometrySnapshot = try geometrySession?.validateArchiveSnapshotForPublication()
        return PlaneWorkspaceArchive(
            viewport: PlaneWorkspaceViewportArchive(
                xLower: viewport.xRange.lowerBound,
                xUpper: viewport.xRange.upperBound,
                yLower: viewport.yRange.lowerBound,
                yUpper: viewport.yRange.upperBound
            ),
            selectedCurveID: curves.contains(where: { $0.id == selectedID })
                ? selectedID
                : (curves.first?.id ?? selectedID),
            curves: curves,
            sliders: sliders.isEmpty ? nil : sliders,
            geometryDocumentID: geometrySnapshot?.documentID.rawValue,
            geometryRevision: geometrySnapshot?.revision.rawValue,
            geometryPartitions: geometrySnapshot?.content.map { partition in
                PlaneWorkspacePartitionArchive(
                    identifier: partition.identifier,
                    contentType: partition.contentType,
                    version: partition.version,
                    payload: Data(partition.bytes)
                )
            }
        )
    }

    func canReplaceWorkspaceFromFile() -> Bool {
        guard !selectedPlot.isEditingWorkspaceFormula else {
            notice = "请先确认或取消当前公式，再打开或恢复作品"
            return false
        }
        notice = nil
        return true
    }

    func restoreArchive(_ archive: PlaneWorkspaceArchive) async throws {
        guard canReplaceWorkspaceFromFile() else {
            throw PlaneWorkspaceArchiveError.activeFormulaDraft
        }
        guard archive.version == 1,
              Set(archive.curves.map(\.id)).count == archive.curves.count,
              archive.curves.isEmpty || archive.curves.contains(where: { $0.id == archive.selectedCurveID }) else {
            throw PlaneWorkspaceArchiveError.invalidArchive
        }
        let currentViewport = selectedPlot.viewConfiguration.viewport
        let viewport = CanvasCartesianViewport(
            xRange: try CanvasRange(lowerBound: archive.viewport.xLower, upperBound: archive.viewport.xUpper),
            yRange: try CanvasRange(lowerBound: archive.viewport.yLower, upperBound: archive.viewport.yUpper),
            size: currentViewport.size
        )
        let configuration = PlaneViewportConfiguration(viewport: viewport)
        let restoredSliders = archive.sliders ?? []
        let restoredSliderPairs = restoredSliders.map { ($0.name, $0.value) }
        var usedNames = Set<String>()
        var restoredRows = try archive.curves.enumerated().map { index, item -> Row in
            guard let mode = PlaneCurveAuthoringMode(rawValue: item.mode) else {
                throw PlaneWorkspaceArchiveError.invalidArchive
            }
            var formulas: [PlaneCurveAuthoringComponent: Formula] = [:]
            for (key, formula) in item.formulas {
                guard let component = PlaneCurveAuthoringComponent(rawValue: key) else {
                    throw PlaneWorkspaceArchiveError.invalidArchive
                }
                formulas[component] = formula
            }
            let requiredComponents: Set<PlaneCurveAuthoringComponent> = switch mode {
            case .explicit: [.explicitFunction]
            case .parametric: [.parametricX, .parametricY]
            case .polar: [.polarRadius]
            }
            let archivedComponents = Set(formulas.keys)
            guard requiredComponents.isSubset(of: archivedComponents) else {
                throw PlaneWorkspaceArchiveError.missingFormula
            }
            guard archivedComponents.isSubset(of: requiredComponents) else {
                throw PlaneWorkspaceArchiveError.invalidArchive
            }
            let parameterDomain: SamplingDomain?
            switch (item.parameterLower, item.parameterUpper) {
            case (let lower?, let upper?):
                parameterDomain = try SamplingDomain(lowerBound: lower, upperBound: upper)
            case (nil, nil):
                parameterDomain = nil
            default:
                throw PlaneWorkspaceArchiveError.invalidArchive
            }
            let plot = try PlaneRealtimePlotModel(
                workspaceID: item.id,
                mode: mode,
                configuration: configuration,
                initialFormulas: formulas,
                initialParameterDomain: parameterDomain,
                initialSliders: restoredSliderPairs,
                resourceActivityObserver: activity.handler(for: item.id)
            )
            let archivedName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name: String
            if let archivedName, !archivedName.isEmpty, usedNames.insert(archivedName).inserted {
                name = archivedName
            } else {
                name = plot.workspaceRegion != nil ? Self.nextRegionName(avoiding: usedNames) : Self.nextFunctionName(avoiding: usedNames)
                usedNames.insert(name)
            }
            return Row(
                plot: plot,
                color: Self.palette[index % Self.palette.count],
                name: name,
                isVisible: item.isVisible,
                group: item.group
            )
        }
        if restoredRows.isEmpty {
            let plot = try PlaneRealtimePlotModel(
                workspaceID: archive.selectedCurveID,
                configuration: configuration,
                initialSliders: restoredSliderPairs,
                resourceActivityObserver: activity.handler(for: archive.selectedCurveID)
            )
            restoredRows = [Row(plot: plot, color: Self.palette[0], name: nil)]
        }
        playbackClockTask?.cancel()
        playbackClockTask = nil
        playbackDirections.removeAll()
        for row in rows { await row.plot.cancelSamplingForHostDeparture() }
        frameObservers.removeAll()
        sliders = restoredSliders
        rows = restoredRows
        selectedID = archive.selectedCurveID
        notice = nil
        for row in restoredRows { observe(row.plot) }
    }

    func applyViewportIntent(_ intent: PlaneViewportIntent) {
        guard !isClosing else { return }
        if case .pan = intent, canvasTool != .pan { return }
        selectedPlot.applyViewportIntent(intent)
        synchronizeViewport()
    }

    func selectCanvasTool(_ tool: PlaneCanvasTool) {
        canvasTool = tool
    }

    func resize(to size: CanvasSize) {
        let configuration = selectedPlot.viewConfiguration
        guard !isClosing, configuration.viewport.size != size,
              let next = try? configuration.resizedWithEqualUnits(to: size) else { return }
        selectedPlot.installViewConfiguration(next)
        synchronizeViewport()
    }

    private func synchronizeViewport() {
        let configuration = selectedPlot.viewConfiguration
        for row in rows where row.id != selectedID {
            row.plot.installViewConfiguration(configuration)
        }
    }

    public func requestCommitSelectedFormulaDraftForDeparture(
        afterCommit: @escaping () -> Void
    ) -> PlaneWorkspaceDraftCommitRequestOutcome {
        guard selectedPlot.isEditingWorkspaceFormula else { return .committed }
        let didCommit = selectedPlot.commitWorkspaceDraft(
            queueIfSampling: true,
            afterCommit: afterCommit
        )
        if didCommit {
            notice = nil
            return .committed
        }
        if selectedPlot.hasQueuedWorkspaceDraftCommit {
            notice = "公式预览完成后将确认草稿并返回首页"
            return .waitingForPreview
        }
        notice = "当前公式草稿尚不能确认；请修正公式或选择丢弃草稿"
        return .notReady
    }

    public func discardSelectedFormulaDraftForDeparture() {
        selectedPlot.cancelWorkspaceDraft()
        notice = nil
    }

    var layers: [PlaneWorkspaceCurveLayer] {
        let visible = rows.filter(\.isVisible)
        let committed = visible.compactMap { row -> PlaneWorkspaceCurveLayer? in
            guard row.plot.workspaceRegion == nil else { return nil }
            let curve = row.plot.frame.curve
            guard !curve.paths.isEmpty else { return nil }
            return PlaneWorkspaceCurveLayer(
                id: row.id,
                curve: curve,
                color: row.color,
                opacity: row.plot.isEditingWorkspaceFormula ? min(row.lineOpacity, 0.36) : row.lineOpacity,
                lineWidth: row.lineWidth,
                dashPattern: row.lineStyle.dashPattern
            )
        }
        let previews = visible.compactMap { row -> PlaneWorkspaceCurveLayer? in
            guard let curve = row.plot.workspaceDraftCurve else { return nil }
            return PlaneWorkspaceCurveLayer(
                id: row.id,
                curve: curve,
                color: row.color,
                opacity: row.lineOpacity,
                lineWidth: row.lineWidth,
                dashPattern: row.lineStyle.dashPattern
            )
        }
        return committed + previews
    }

    public func cancelSamplingForHostDeparture() async {
        isClosing = true
        for row in rows {
            row.plot.cancelWorkspaceDraft()
            await row.plot.cancelSamplingForHostDeparture()
        }
    }

    private func canLeaveCurrentDraft(then action: @escaping () -> Void) -> Bool {
        guard selectedPlot.commitWorkspaceDraft(queueIfSampling: true, afterCommit: action) else {
            notice = "请先完成或取消当前公式，再切换曲线"
            return false
        }
        notice = nil
        return true
    }

    private func observe(_ plot: PlaneRealtimePlotModel) {
        plot.keyboardDiagnostics=keyboardDiagnostics
        frameObservers.append(plot.objectWillChange.sink { [weak self, weak plot] _ in
            Task { @MainActor [weak self, weak plot] in
                guard let self, let plot else { return }
                self.registerCommittedObjectIfNeeded(plot)
                self.objectWillChange.send()
            }
        })
    }

    private func registerCommittedObjectIfNeeded(_ plot: PlaneRealtimePlotModel) {
        guard let index = rows.firstIndex(where: { $0.id == plot.workspaceObjectID }),
              rows[index].name == nil,
              rows[index].hasCommittedObject else { return }
        let usedNames = Set(rows.compactMap(\.name))
        rows[index].name = rows[index].isRegion ? Self.nextRegionName(avoiding: usedNames) : Self.nextFunctionName(avoiding: usedNames)
    }

    func componentLabel(for row: Row, component: PlaneCurveAuthoringComponent) -> String {
        if row.isRegion { return row.name ?? "集合" }
        let name = row.name ?? "f"
        return switch row.plot.curveAuthoringMode {
        case .explicit:
            "\(name)(x)"
        case .parametric:
            "\(name) · \(component.label)"
        case .polar:
            "\(name)(θ)"
        }
    }

    private static func nextRegionName(avoiding usedNames:Set<String>)->String {
        var suffix=1
        while usedNames.contains("集合 \(suffix)") { suffix += 1 }
        return "集合 \(suffix)"
    }

    private static func nextFunctionName(avoiding usedNames: Set<String>) -> String {
        let baseNames = ["f", "g", "h", "p", "q", "r", "s", "u", "v", "w"]
        for name in baseNames where !usedNames.contains(name) { return name }
        var suffix = 1
        while usedNames.contains("f\(suffix)") { suffix += 1 }
        return "f\(suffix)"
    }

    static let palette = [
        CGColor(red: 0.13, green: 0.35, blue: 0.76, alpha: 1),
        CGColor(red: 0.75, green: 0.23, blue: 0.19, alpha: 1),
        CGColor(red: 0.05, green: 0.51, blue: 0.37, alpha: 1),
        CGColor(red: 0.54, green: 0.28, blue: 0.73, alpha: 1),
        CGColor(red: 0.67, green: 0.38, blue: 0.07, alpha: 1),
    ]
}

@MainActor
private final class WorkspaceActivity {
    let observer: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    private var sampling = Set<UUID>()

    init(observer: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?) {
        self.observer = observer
    }

    func handler(for id: UUID) -> @MainActor @Sendable (PlaneHostResourceActivity) -> Void {
        { [weak self] activity in self?.receive(activity, from: id) }
    }

    func receive(_ activity: PlaneHostResourceActivity, from id: UUID) {
        if case .sampling(let active) = activity {
            let wasActive = !sampling.isEmpty
            if active { sampling.insert(id) } else { sampling.remove(id) }
            if wasActive != !sampling.isEmpty { observer?(.sampling(isActive: !sampling.isEmpty)) }
        } else {
            observer?(activity)
        }
    }
}

/// The App-hosted workspace. The standalone validation view keeps its diagnostic controls.
public struct PlaneFormalWorkspaceView: View {
    @ObservedObject private var workspace: PlaneWorkspaceModel
    private let onActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)?
    @State private var showsExpressions = true
    @State private var showsKeyboard = true
    @State private var showsInspector = false
    @State private var showsGeometryWorkspace = false
    @State private var geometryToolDestination: PlaneGeometryToolDestination = .workspace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calculatorUsesExternalKeyboard) private var usesExternalKeyboard
    @State private var keepsComplexSurface = false
    @State private var canvasModeOverride: PlaneCanvasDisplayMode?
    @State private var showsCommittedFormulaPreview = true
    @State private var geometryArchiveSession: PlaneGeometryDocumentArchiveSession
    @State private var openedArchive: PlaneWorkspaceArchive?

    public init(
        workspace: PlaneWorkspaceModel,
        onActivity: (@MainActor @Sendable (PlaneHostResourceActivity) -> Void)? = nil
    ) {
        self.workspace = workspace
        self.onActivity = onActivity
        let geometrySession = try! PlaneGeometryWorkspaceView.makeEmptySession()
        self._geometryArchiveSession = State(initialValue: geometrySession)
        self._openedArchive = State(initialValue: try? workspace.makeArchive(geometrySession: geometrySession))
    }

    private var supportsComplexView: Bool {
        if #available(macOS 14.0, *) { return true }
        return false
    }

    private var hasCanvasObjects: Bool {
        !workspace.objectRows.isEmpty || !workspace.sliders.isEmpty
    }

    public var body: some View {
        let plot = workspace.selectedPlot
        let selectedRegion = plot.workspaceDraftRegion ?? plot.workspaceRegion
        let selectedIsComplex = selectedRegion?.isComplexMagnitude == true
        let visibleComplexRow = selectedIsComplex
            ? workspace.rows.first { $0.id == plot.workspaceObjectID && $0.isVisible } : nil
        let canShowComplexSurface = supportsComplexView && visibleComplexRow != nil
            && selectedRegion?.complexMagnitudeUnsupportedReason == nil
        let canvasMode = PlaneCanvasDisplayMode.resolved(
            override: canvasModeOverride, selectedIsComplex: selectedIsComplex,
            canShowComplexSurface: canShowComplexSurface, supportsComplexView: supportsComplexView
        )
        let complexCanvas = canvasMode != .real
        let complex3D = canvasMode == .complexModulus
        let isShowingSurface = complex3D || (keepsComplexSurface && !reduceMotion && canShowComplexSurface)
        let background = workspace.resolvedCanvasBackground(isDark: colorScheme == .dark)
        CalculatorWorkspaceShell(
            showsObjects: showsExpressions && hasCanvasObjects,
            showsInspector: showsInspector,
            objectsWidth: 288,
            inspectorWidth: 266,
            objectsAccessibilityLabel: "曲线对象区",
            objectsAccessibilityIdentifier: "plane-expression-panel",
            inspectorAccessibilityLabel: workspace.inspectedRow != nil ? "曲线编辑器" :
                (workspace.inspectedSlider != nil ? "滑动条编辑器" : "画布与键盘设置"),
            inspectorAccessibilityIdentifier: "plane-inspector-panel"
        ) {
            PlaneRealtimePlotRenderSurface(
                frame: plot.frame, showsFormula: false,
                didAcceptPlane: plot.acceptRenderInput,
                didCompletePlane: plot.markPlaneFrameTransactionCompleted,
                didAcceptFormula: plot.acceptFormulaRenderInput,
                didCompleteFormula: plot.markFormulaFrameTransactionCompleted,
                didIntent: workspace.applyViewportIntent,
                didResize: { size in Task { @MainActor in workspace.resize(to: size) } },
                workspaceLayers: complexCanvas ? [] : workspace.layers,
                canvasBackgroundColor: background,
                axesGridStyle: workspace.axesGridStyle(for: background),
                didSelectCurve: { id in
                    workspace.select(id, beginsEditing: false)
                    workspace.inspectCurve(id)
                },
                didTapCanvas: { hitID in
                    showsCommittedFormulaPreview = false
                    workspace.inspectCurve(hitID)
                },
                didChangeResourceActivity: { activity in
                    if case .viewportGesture(let isActive) = activity {
                        for row in workspace.rows {
                            row.plot.setViewportGestureActive(isActive)
                        }
                    }
                    onActivity?(activity)
                }
            )
            .background(Color(cgColor: background))
            .overlay {
                let viewport=plot.viewConfiguration.viewport
                let regions=workspace.rows.filter(\.isVisible).compactMap { row in
                    (row.plot.workspaceDraftRegion ?? row.plot.workspaceRegion).map { ($0,Color(cgColor:row.color)) }
                }
                if #available(macOS 14.0, *) {
                    let x = viewport.xRange.lowerBound...viewport.xRange.upperBound
                    let y = viewport.yRange.lowerBound...viewport.yRange.upperBound
                    if complexCanvas {
                        PlaneWorkspaceComplexRegionOverlay(
                            layers: regions.filter { $0.0.isComplexMagnitude }, x: x, y: y,
                            background: Color(cgColor: background),
                            foreground: PlaneWorkspaceModel.isDarkCanvas(background) ? .white : .black
                        )
                    } else if !regions.isEmpty {
                        PlaneWorkspaceRegionOverlay(layers:regions.filter { !$0.0.isComplexMagnitude },x:x,y:y)
                    }
                }
            }
            .overlay {
                if #available(macOS 14.0, *), isShowingSurface, let selectedRegion, let row = visibleComplexRow,
                   let surface = PlaneComplexSurfaceView(
                    region: selectedRegion, color: Color(cgColor: row.color), isSpatial: complex3D,
                    didReturnToPlane: {
                        guard canvasModeOverride != .complexModulus else { return }
                        withAnimation(.easeOut(duration: 0.15)) { keepsComplexSurface = false }
                    }
                   ) {
                    surface
                        .onAppear { keepsComplexSurface = true }
                        .allowsHitTesting(complex3D)
                        .accessibilityHidden(!complex3D)
                        .transition(.opacity)
                }
            }
            .overlay {
                if !complexCanvas, let markerSet = workspace.currentSamplingInspectionMarkerSet {
                    Canvas { context, size in
                        let viewport = plot.viewConfiguration.viewport
                        let xLower = viewport.xRange.lowerBound
                        let xUpper = viewport.xRange.upperBound
                        let yLower = viewport.yRange.lowerBound
                        let yUpper = viewport.yRange.upperBound
                        func screenX(_ value: Double) -> CGFloat {
                            let clipped = min(max(value, xLower), xUpper)
                            return CGFloat((clipped - xLower) / (xUpper - xLower)) * size.width
                        }
                        let axisYValue = min(max(0, yLower), yUpper)
                        let axisY = size.height - CGFloat((axisYValue - yLower) / (yUpper - yLower)) * size.height

                        for marker in markerSet.markers {
                            switch marker.location {
                            case .point(let parameter):
                                let center = CGPoint(x: screenX(parameter), y: axisY)
                                let point = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
                                context.fill(Path(ellipseIn: point), with: .color(.red))
                                context.stroke(Path(ellipseIn: point.insetBy(dx: -2, dy: -2)), with: .color(.white), lineWidth: 1.5)
                            case .interval(let lower, let upper):
                                let x1 = screenX(lower)
                                let x2 = screenX(upper)
                                let rect = CGRect(x: min(x1, x2), y: 0, width: max(2, abs(x2 - x1)), height: size.height)
                                context.fill(Path(rect), with: .color(.red.opacity(0.12)))
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment:.bottomLeading) {
                if !complexCanvas, let row = workspace.rows.first(where: { $0.id == plot.workspaceObjectID && $0.isVisible }),
                   let label = PlaneRealtimePlotModel.realDegeneracyLabel(
                    row.plot.isEditingWorkspaceFormula ? row.plot.workspaceDraftRegion : row.plot.workspaceRegion
                   ) {
                    Text("当前集合：\(label)")
                        .font(.caption)
                        .padding(.horizontal,8)
                        .padding(.vertical,5)
                        .background(.regularMaterial,in:Capsule())
                        .padding(8)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("plane-real-degenerate-status")
                }
            }
            .onChange(of: canShowComplexSurface) { supported in
                if !supported { keepsComplexSurface = false }
            }
            .onChange(of: complex3D) { spatial in
                if !spatial && reduceMotion { keepsComplexSurface = false }
            }
            .onChange(of: reduceMotion) { reduced in
                if reduced && !complex3D { keepsComplexSurface = false }
            }
            .onChange(of: workspace.selectedID) { _ in
                keepsComplexSurface = false
                canvasModeOverride = nil
            }
            // Extend only the drawing layer below the titlebar, keeping controls in its safe area.
            .ignoresSafeArea(.container, edges: .top)
            .accessibilityLabel(complex3D ? "复模三维坐标图" : (complexCanvas ? "复平面坐标图" : "平面坐标图"))
        } toolbar: {
            PlaneWorkspaceChrome(
                workspace: workspace,
                showsExpressions: Binding(
                    get: { showsExpressions && hasCanvasObjects },
                    set: { if hasCanvasObjects { showsExpressions = $0 } }
                ),
                showsKeyboard: $showsKeyboard,
                showsInspector: $showsInspector,
                canUndo: plot.canUndoFormulaEditing,
                canRedo: plot.canRedoFormulaEditing,
                canvasMode: canvasMode,
                supportsComplexView: supportsComplexView,
                canShowComplexSurface: canShowComplexSurface,
                onChangeCanvasMode: { canvasModeOverride = $0 },
                onSave: saveWorkspace,
                onOpen: openWorkspace,
                onRestoreOpened: restoreOpenedWorkspace,
                onOpenGeometry: showGeometry
            )
        } objectsContent: {
            expressionPanelContent
        } inspectorContent: {
            inspectorPanelContent
        } bottomBar: {
            let keyboardAnimation: Animation? = reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)
            if isShowingSurface {
                // Display only: leaving 3D restores the same formula draft and keyboard state.
                EmptyView()
            } else if plot.isEditingWorkspaceFormula {
                PlaneRealtimePlotInputOverlay(
                    model: plot, workspaceEditing: true, showsKeyboard: showsKeyboard,
                    onToggleKeyboard: {
                        withAnimation(keyboardAnimation) {
                            showsKeyboard.toggle()
                        }
                    },
                    commitCircle: usesExternalKeyboard ? nil : { command in
                        _ = try PlaneGeometryWorkspaceView.commitCircleCommand(command, in: &geometryArchiveSession)
                        showGeometry(.workspace)
                    },
                    onActivity: onActivity,
                    keyboardHandedness: workspace.keyboardHandedness
                )
                .id(plot.workspaceObjectID)
                .onDisappear { onActivity?(.formulaSelection(isActive: false)) }
            } else if !usesExternalKeyboard {
                PlaneRealtimePlotInputOverlay(
                    model: plot,
                    workspaceIdlePreview: true,
                    showsCommittedFormulaPreview: showsCommittedFormulaPreview,
                    showsKeyboard: false,
                    onActivateIdlePreview: {
                        withAnimation(keyboardAnimation) {
                            if showsCommittedFormulaPreview {
                                workspace.select(workspace.selectedID)
                            } else {
                                workspace.add(.explicit)
                            }
                            showsKeyboard = true
                        }
                    },
                    onActivity: onActivity
                )
            }
        }
        .overlay(alignment: .trailing) {
            if showsGeometryWorkspace {
                GeometryReader { geometry in
                    let panelWidth = min(960, max(800, geometry.size.width * 0.56))
                    let panelHeight = min(geometry.size.height - 24, 900)
                    PlaneGeometryWorkspaceView(
                        session: $geometryArchiveSession,
                        destination: geometryToolDestination,
                        onClose: { showsGeometryWorkspace = false }
                    )
                    .frame(width: panelWidth, height: panelHeight)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(.white.opacity(0.14), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 24, x: -8, y: 10)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(20)
            }
        }
    }

    private func showGeometry(_ destination: PlaneGeometryToolDestination) {
        geometryToolDestination = destination
        showsGeometryWorkspace = true
    }

    private func saveWorkspace() {
        let panel = NSSavePanel()
        PlaneWorkspaceFiles.configureSavePanel(panel)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                // Capture only after the user confirms the destination so the file
                // represents the latest committed workspace state at confirmation.
                let archive = try workspace.makeArchive(geometrySession: geometryArchiveSession)
                try PlaneWorkspaceFiles.write(archive,to:url)
                openedArchive = archive
            } catch {
                Self.presentFileError(error)
            }
        }
    }

    private func openWorkspace() {
        guard workspace.canReplaceWorkspaceFromFile() else { return }
        let panel = NSOpenPanel()
        PlaneWorkspaceFiles.configureOpenPanel(panel)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let archive = try PlaneWorkspaceFiles.read(from:url)
                let geometrySession = try archive.makeGeometrySession()
                Task { @MainActor in
                    do {
                        try await workspace.restoreArchive(archive)
                        geometryArchiveSession = geometrySession
                        openedArchive = archive
                    } catch {
                        Self.presentFileError(error)
                    }
                }
            } catch {
                Self.presentFileError(error)
            }
        }
    }

    private func restoreOpenedWorkspace() {
        guard let openedArchive, workspace.canReplaceWorkspaceFromFile() else { return }
        let geometrySession: PlaneGeometryDocumentArchiveSession
        do { geometrySession = try openedArchive.makeGeometrySession() }
        catch { Self.presentFileError(error); return }
        Task { @MainActor in
            do {
                try await workspace.restoreArchive(openedArchive)
                geometryArchiveSession = geometrySession
            }
            catch { Self.presentFileError(error) }
        }
    }


    @MainActor
    private static func presentFileError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.runModal()
    }

    private var expressionPanelContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("对象区").font(.headline)
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(workspace.objectRows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, index: index)
                    }
                    ForEach(workspace.sliders) { slider in
                        sliderRowView(slider)
                    }
                }
            }
            .frame(maxHeight: 280)
            if workspace.objectRows.isEmpty && workspace.sliders.isEmpty {
                Text("确认公式或新增滑动条后，会显示在这里。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }

            if let notice = workspace.notice, workspace.selectedPlot.isEditingWorkspaceFormula {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("plane-authoring-notice")
            }
        }
    }

    private var inspectorPanelContent: some View {
        Group {
            if let row = workspace.inspectedRow {
                curveInspectorPanel(for: row)
            } else if let slider = workspace.inspectedSlider {
                sliderInspectorPanel(for: slider)
            } else {
                canvasSettingsInspectorPanel
            }
        }
    }

    private func curveInspectorPanel(for row: PlaneWorkspaceModel.Row) -> some View {
        let plot = row.plot
        let component = plot.activeAuthoringComponent
        let colorBinding = Binding<Color>(
            get: { Color(cgColor: row.color) },
            set: { newValue in
                let cg = NSColor(newValue).usingColorSpace(.sRGB)?.cgColor ?? NSColor(newValue).cgColor
                workspace.setCurveColor(cg, for: row.id)
            }
        )
        let lineWidthBinding = Binding<Double>(
            get: { Double(row.lineWidth) },
            set: { workspace.setCurveLineWidth(CGFloat($0), for: row.id) }
        )
        let opacityBinding = Binding<Double>(
            get: { Double(row.lineOpacity) },
            set: { workspace.setCurveOpacity(CGFloat($0), for: row.id) }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(row.isRegion ? "集合编辑器" : "曲线编辑器")
                    .font(.headline)
                Spacer()
                Button("画布设置") {
                    workspace.inspectCurve(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            inspectorValue(label: "类型", value: plot.curveAuthoringMode.workspaceTitle)

            HStack {
                Text("公式").foregroundStyle(.secondary).font(.callout)
                Spacer(minLength: 8)
                if plot.curveAuthoringMode == .parametric, let layout = plot.committedWorkspaceDisplayLayout() {
                    PlaneParametricEquationDisplay(layout: layout, suffix: plot.committedParametricRangeSuffix)
                        .frame(width: 152, height: 48, alignment: .trailing)
                } else {
                    PlaneCommittedFormula(layout: plot.committedLayout(for: component))
                        .frame(width: 140, height: 28, alignment: .trailing)
                }
            }

            Toggle("显示曲线", isOn: Binding(
                get: { row.isVisible },
                set: { newValue in
                    if newValue != row.isVisible { workspace.toggleVisibility(row.id) }
                }
            ))
            .font(.callout)

            Divider()

            ColorSwatchPickerRow(
                title: "颜色",
                swatches: PlaneWorkspaceModel.palette,
                currentColor: row.color,
                pickerColor: colorBinding,
                onSelectSwatch: { workspace.setCurveColor($0, for: row.id) }
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("线条种类").font(.caption).foregroundStyle(.secondary)
                Picker("线条种类", selection: Binding(
                    get: { row.lineStyle },
                    set: { workspace.setCurveLineStyle($0, for: row.id) }
                )) {
                    ForEach(PlaneCurveLineStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("线条粗细").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(row.lineWidth, specifier: "%.1f") pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: lineWidthBinding, in: 1...8, step: 0.5)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("不透明度").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((row.lineOpacity * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: opacityBinding, in: 0.15...1.0, step: 0.05)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("组织与命名").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("名称").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    TextField("f", text: Binding(
                        get: { row.name ?? "" },
                        set: { workspace.renameCurve($0, for: row.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                }
                HStack(spacing: 6) {
                    Text("分组").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    TextField("未分组", text: Binding(
                        get: { row.group ?? "" },
                        set: { workspace.setCurveGroup($0, for: row.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                }
                HStack(spacing: 8) {
                    Text("顺序").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    Button { workspace.moveCurve(row.id, offset: -1) } label: {
                        Label("上移", systemImage: "arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button { workspace.moveCurve(row.id, offset: 1) } label: {
                        Label("下移", systemImage: "arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private func sliderInspectorPanel(for slider: PlaneWorkspaceSlider) -> some View {
        let colorBinding = Binding<Color>(
            get: { Color(cgColor: slider.cgColor) },
            set: { newValue in
                let cg = NSColor(newValue).usingColorSpace(.sRGB)?.cgColor ?? NSColor(newValue).cgColor
                workspace.setSliderColor(cg, for: slider.id)
            }
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("滑动条编辑器")
                    .font(.headline)
                Spacer()
                Button("画布设置") {
                    workspace.inspectSlider(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Text("当前值").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.3f", slider.value))
                    .font(.callout.monospacedDigit())
            }

            HStack(spacing: 6) {
                Text("范围").font(.callout).foregroundStyle(.secondary)
                Spacer()
                TextField("最小", value: Binding(
                    get: { slider.lowerBound },
                    set: { workspace.setSliderBounds(lower: $0, upper: max(slider.upperBound, $0 + 0.01), for: slider.id) }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
                Text("~").foregroundStyle(.secondary)
                TextField("最大", value: Binding(
                    get: { slider.upperBound },
                    set: { workspace.setSliderBounds(lower: min(slider.lowerBound, $0 - 0.01), upper: $0, for: slider.id) }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 64)
            }

            HStack(spacing: 6) {
                Text("步长").font(.callout).foregroundStyle(.secondary)
                Spacer()
                TextField("连续", value: Binding(
                    get: { slider.step },
                    set: { workspace.setSliderStep($0, for: slider.id) }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 84)
                Button {
                    workspace.toggleSliderPlayback(slider.id)
                } label: {
                    Image(systemName: slider.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let step = slider.step, step > 0 {
                Toggle("离散吸附步长", isOn: Binding(
                    get: { slider.snapsToStep },
                    set: { workspace.setSliderSnapsToStep($0, for: slider.id) }
                ))
                .font(.callout)
            }

            HStack(spacing: 6) {
                Text("运行方式").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Picker("运行方式", selection: Binding(
                    get: { slider.playbackMode },
                    set: { workspace.setSliderPlaybackMode($0, for: slider.id) }
                )) {
                    ForEach(PlaneSliderPlaybackMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 136)
            }

            Toggle("启用显示", isOn: Binding(
                get: { slider.isVisible },
                set: { newValue in
                    if newValue != slider.isVisible { workspace.toggleSliderVisibility(slider.id) }
                }
            ))
            .font(.callout)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("颜色").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    ColorPicker("", selection: colorBinding, supportsOpacity: false)
                        .labelsHidden()
                }
                HStack(spacing: 8) {
                    ForEach(Array(PlaneWorkspaceModel.palette.enumerated()), id: \.offset) { _, swatch in
                        let isSelected = colorsApproximatelyEqual(swatch, slider.cgColor)
                        Button {
                            workspace.setSliderColor(swatch, for: slider.id)
                        } label: {
                            Circle()
                                .fill(Color(cgColor: swatch))
                                .frame(width: 18, height: 18)
                                .overlay {
                                    if isSelected {
                                        Circle().stroke(Color.primary, lineWidth: 2)
                                            .padding(-2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("组织与命名").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("变量").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    TextField("a", text: Binding(
                        get: { slider.name },
                        set: { workspace.renameSlider($0, for: slider.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                }
                HStack(spacing: 6) {
                    Text("分组").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    TextField("未分组", text: Binding(
                        get: { slider.group ?? "" },
                        set: { workspace.setSliderGroup($0, for: slider.id) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                }
                HStack(spacing: 8) {
                    Text("顺序").font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                    Button { workspace.moveSlider(slider.id, offset: -1) } label: {
                        Label("上移", systemImage: "arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button { workspace.moveSlider(slider.id, offset: 1) } label: {
                        Label("下移", systemImage: "arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                    Button(role: .destructive) {
                        workspace.removeSlider(slider.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var canvasSettingsInspectorPanel: some View {
        let backgroundColorBinding = Binding<Color>(
            get: { Color(cgColor: workspace.resolvedCanvasBackground(isDark: colorScheme == .dark)) },
            set: { newValue in
                let cg = NSColor(newValue).usingColorSpace(.sRGB)?.cgColor ?? NSColor(newValue).cgColor
                workspace.setCustomCanvasBackgroundColor(cg)
            }
        )

        return VStack(alignment: .leading, spacing: 10) {
            Text("画布与键盘设置")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("画布种类").font(.caption).foregroundStyle(.secondary)
                Picker("画布种类", selection: Binding(
                    get: { workspace.canvasKind },
                    set: { workspace.setCanvasKind($0) }
                )) {
                    ForEach(PlaneCanvasKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Toggle("显示坐标轴", isOn: Binding(
                get: { workspace.showsAxes },
                set: { workspace.setShowsAxes($0) }
            ))
            .font(.callout)

            Toggle("显示网格", isOn: Binding(
                get: { workspace.showsGrid },
                set: { workspace.setShowsGrid($0) }
            ))
            .font(.callout)

            Toggle("显示坐标轴刻度", isOn: Binding(
                get: { workspace.showsTickLabels },
                set: { workspace.setShowsTickLabels($0) }
            ))
            .font(.callout)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("坐标轴刻度间距").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(workspace.tickSpacing.rounded())) px")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { workspace.tickSpacing },
                        set: { workspace.setTickSpacing($0) }
                    ),
                    in: 70...120,
                    step: 2
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("画布颜色").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    ColorPicker("", selection: backgroundColorBinding, supportsOpacity: false)
                        .labelsHidden()
                }
                HStack(spacing: 8) {
                    ForEach(PlaneCanvasBackgroundPreset.allCases) { preset in
                        let isSelected = workspace.canvasBackgroundPreset == preset
                        Button {
                            workspace.selectCanvasBackgroundPreset(preset)
                        } label: {
                            Circle()
                                .fill(Color(cgColor: preset.color(isDark: colorScheme == .dark)))
                                .frame(width: 20, height: 20)
                                .overlay {
                                    Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1)
                                }
                                .overlay {
                                    if isSelected {
                                        Circle().stroke(Color.accentColor, lineWidth: 2)
                                            .padding(-2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .help(preset.title)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("键盘左右偏好").font(.caption).foregroundStyle(.secondary)
                Picker("键盘左右偏好", selection: $workspace.keyboardHandedness) {
                    Text("左手").tag(MathKeyboardHandedness.left)
                    Text("右手").tag(MathKeyboardHandedness.right)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private func colorsApproximatelyEqual(_ lhs: CGColor, _ rhs: CGColor) -> Bool {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let l = lhs.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              let r = rhs.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
              l.count >= 3, r.count >= 3 else {
            return false
        }
        return abs(l[0] - r[0]) < 0.02 && abs(l[1] - r[1]) < 0.02 && abs(l[2] - r[2]) < 0.02
    }

    private func inspectorValue(label: String, value: String) -> some View {
        InspectorKeyValueRow(label: label, value: value)
    }

    private func rowView(_ row: PlaneWorkspaceModel.Row, index: Int) -> some View {
        let indexedObject = row.isRegion ? "第 \(index + 1) 个集合" : "第 \(index + 1) 条曲线"
        return HStack(alignment: .center, spacing: 7) {
            PlaneObjectVisibilityColorButton(
                isVisible: row.isVisible,
                color: row.color,
                accessibilityLabel: row.isVisible ? "隐藏\(indexedObject)" : "显示\(indexedObject)",
                accessibilityIdentifier: "plane-visibility-\(index)",
                onToggleVisibility: { workspace.toggleVisibility(row.id) },
                onColorChange: { workspace.setCurveColor($0, for: row.id) }
            )

            VStack(alignment: .leading, spacing: 4) {
                if row.plot.curveAuthoringMode == .parametric {
                    HStack(alignment: .center, spacing: 6) {
                        PlaneObjectNameView(rawName: row.name ?? "f", formulaLayout: nil,
                                            fallbackLabel: row.name ?? "f",
                                            onRename: { workspace.renameCurve($0, for: row.id) })
                        Button {
                            showsCommittedFormulaPreview = true
                            workspace.select(row.id)
                        } label: {
                            PlaneObjectFormulaDisplay(layout: row.plot.committedWorkspaceDisplayLayout(),
                                                      suffix: row.plot.committedParametricRangeSuffix)
                                .frame(minHeight: 46, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("编辑\(indexedObject)的参数方程")
                        .accessibilityIdentifier("plane-expression-\(index)-parametric")
                    }
                } else {
                    ForEach(row.plot.workspaceComponents) { component in
                        HStack(alignment: .center, spacing: 6) {
                            PlaneObjectNameView(
                                rawName: row.name ?? (row.isRegion ? "集合" : "f"),
                                formulaLayout: row.isRegion ? nil : PlaneFormulaLayoutHelper.curveNameLayout(
                                    name: row.name ?? "f",
                                    mode: row.plot.curveAuthoringMode,
                                    component: component
                                ),
                                fallbackLabel: workspace.componentLabel(for: row, component: component),
                                onRename: { workspace.renameCurve($0, for: row.id) }
                            )

                            Button {
                                showsCommittedFormulaPreview = true
                                workspace.select(row.id, component: component)
                            } label: {
                                PlaneObjectFormulaDisplay(layout: row.plot.committedLayout(for: component))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("编辑\(indexedObject)的 \(component.label)")
                            .accessibilityIdentifier("plane-expression-\(index)-\(component.rawValue)")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                workspace.inspectCurve(row.id)
                showsInspector = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("更多属性")
            .accessibilityLabel("编辑\(indexedObject)属性")
            .accessibilityIdentifier("plane-inspect-\(index)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            workspace.selectedID == row.id ? Color.primary.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private func sliderRowView(_ slider: PlaneWorkspaceSlider) -> some View {
        PlaneWorkspaceSliderRowView(
            slider: slider,
            isInspected: workspace.inspectedSliderID == slider.id,
            onCyclePlaybackMode: { workspace.cycleSliderPlaybackMode(slider.id) },
            onSelectPlaybackMode: { workspace.setSliderPlaybackMode($0, for: slider.id) },
            onValueChange: { workspace.setSliderValue($0, for: slider.id, isInteractive: true) },
            onDragEnded: { workspace.settleSliders() },
            onTogglePlay: { workspace.toggleSliderPlayback(slider.id) },
            onInspect: {
                workspace.inspectSlider(slider.id)
                showsInspector = true
            },
            onRemove: { workspace.removeSlider(slider.id) }
        )
    }
}

private struct PlaneWorkspaceSliderRowView: View {
    let slider: PlaneWorkspaceSlider
    let isInspected: Bool
    let onCyclePlaybackMode: @MainActor @Sendable () -> Void
    let onSelectPlaybackMode: @MainActor @Sendable (PlaneSliderPlaybackMode) -> Void
    let onValueChange: @MainActor @Sendable (Double) -> Void
    let onDragEnded: @MainActor @Sendable () -> Void
    let onTogglePlay: @MainActor @Sendable () -> Void
    let onInspect: @MainActor @Sendable () -> Void
    let onRemove: @MainActor @Sendable () -> Void

    private var formattedValue: String {
        let v = abs(slider.value) < 0.005 ? 0.0 : slider.value
        return String(format: "%.2f", v)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // 1. 左侧：运行方式图标（点击循环切换，右键选择具体模式）
            Button(action: onCyclePlaybackMode) {
                PlanePlaybackModeIcon(
                    mode: slider.playbackMode,
                    color: Color(cgColor: slider.cgColor)
                )
                .frame(width: 24, height: 24)
                .background(Color(cgColor: slider.cgColor).opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .help("运行方式：\(slider.playbackMode.title)（点击切换）")
            .contextMenu {
                ForEach(PlaneSliderPlaybackMode.allCases) { mode in
                    Button {
                        onSelectPlaybackMode(mode)
                    } label: {
                        Label(mode.title, systemImage: mode.systemImage)
                    }
                }
                Divider()
                Button("更多属性…", action: onInspect)
                Button("删除滑动条", role: .destructive, action: onRemove)
            }
            .accessibilityLabel("运行方式 \(slider.playbackMode.title)")
            .accessibilityIdentifier("plane-slider-mode-\(slider.name)")

            // 2. 中间主体：参数名与当前值 + 简洁滑动轨道 + 左右端点
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 4) {
                    if let nameLayout = PlaneFormulaLayoutHelper.sliderNameLayout(slider.name) {
                        let w = max(14, min(48, nameLayout.plan.bounds.size.width * 0.78 + 2))
                        PlaneCommittedFormula(layout: nameLayout, maxScale: 0.78)
                            .frame(width: w, height: 20, alignment: .leading)
                    } else {
                        Text(slider.name)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                    }
                    Text("= \(formattedValue)")
                        .font(.system(size: 13, weight: .regular, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                PlaneSliderTrackView(
                    value: slider.value,
                    lowerBound: slider.lowerBound,
                    upperBound: slider.upperBound,
                    step: slider.step,
                    snapsToStep: slider.snapsToStep,
                    accentColor: Color(cgColor: slider.cgColor),
                    onValueChange: onValueChange,
                    onDragEnded: onDragEnded
                )
                .accessibilityLabel("滑动条 \(slider.name)")
                .accessibilityIdentifier("plane-slider-\(slider.name)")

                HStack {
                    Text(PlaneParameterRangeInput.text(for: slider.lowerBound))
                    Spacer()
                    Text(PlaneParameterRangeInput.text(for: slider.upperBound))
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 3. 右上角：运动 / 暂停按钮 + 更多属性按钮
            HStack(spacing: 4) {
                Button(action: onTogglePlay) {
                    Image(systemName: slider.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(slider.isPlaying ? Color(cgColor: slider.cgColor) : .secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help(slider.isPlaying ? "暂停" : "自动运动")
                .accessibilityLabel(slider.isPlaying ? "暂停 \(slider.name)" : "播放 \(slider.name)")
                .accessibilityIdentifier("plane-slider-play-\(slider.name)")

                Button(action: onInspect) {
                    Image(systemName: "ellipsis")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("更多属性")
                .accessibilityLabel("编辑滑动条 \(slider.name) 属性")
                .accessibilityIdentifier("plane-slider-inspect-\(slider.name)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            isInspected ? Color.primary.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contextMenu {
            Button("更多属性…", action: onInspect)
            Divider()
            Button("删除滑动条", role: .destructive, action: onRemove)
        }
    }
}

private struct PlanePlaybackModeIcon: View {
    let mode: PlaneSliderPlaybackMode
    let color: Color

    var body: some View {
        SwiftUI.Canvas { context, size in
            let w = size.width
            let h = size.height
            let cy = h / 2

            switch mode {
            case .onceForward:
                // 向右虚线箭头
                var shaft = Path()
                shaft.move(to: CGPoint(x: 3.5, y: cy))
                shaft.addLine(to: CGPoint(x: w - 4.5, y: cy))
                context.stroke(
                    shaft,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2.2, 2.2])
                )
                var head = Path()
                head.move(to: CGPoint(x: w - 6.5, y: cy - 3.2))
                head.addLine(to: CGPoint(x: w - 3.0, y: cy))
                head.addLine(to: CGPoint(x: w - 6.5, y: cy + 3.2))
                context.stroke(head, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

            case .onceBackward:
                // 向左虚线箭头
                var shaft = Path()
                shaft.move(to: CGPoint(x: w - 3.5, y: cy))
                shaft.addLine(to: CGPoint(x: 4.5, y: cy))
                context.stroke(
                    shaft,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2.2, 2.2])
                )
                var head = Path()
                head.move(to: CGPoint(x: 6.5, y: cy - 3.2))
                head.addLine(to: CGPoint(x: 3.0, y: cy))
                head.addLine(to: CGPoint(x: 6.5, y: cy + 3.2))
                context.stroke(head, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

            case .pingPong:
                // 循环箭头
                let center = CGPoint(x: w / 2, y: cy)
                let radius = min(w, h) * 0.30
                var topArc = Path()
                topArc.addArc(center: center, radius: radius, startAngle: .degrees(195), endAngle: .degrees(-15), clockwise: false)
                context.stroke(topArc, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                let topTip = CGPoint(
                    x: center.x + radius * cos(-15 * .pi / 180),
                    y: center.y + radius * sin(-15 * .pi / 180)
                )
                var topHead = Path()
                topHead.move(to: CGPoint(x: topTip.x - 2.6, y: topTip.y - 0.6))
                topHead.addLine(to: topTip)
                topHead.addLine(to: CGPoint(x: topTip.x - 0.1, y: topTip.y - 2.8))
                context.stroke(topHead, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                var bottomArc = Path()
                bottomArc.addArc(center: center, radius: radius, startAngle: .degrees(15), endAngle: .degrees(165), clockwise: false)
                context.stroke(bottomArc, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                let bottomTip = CGPoint(
                    x: center.x + radius * cos(165 * .pi / 180),
                    y: center.y + radius * sin(165 * .pi / 180)
                )
                var bottomHead = Path()
                bottomHead.move(to: CGPoint(x: bottomTip.x + 2.6, y: bottomTip.y + 0.6))
                bottomHead.addLine(to: bottomTip)
                bottomHead.addLine(to: CGPoint(x: bottomTip.x + 0.1, y: bottomTip.y + 2.8))
                context.stroke(bottomHead, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

            case .continuousForward:
                // 两个向右实箭头
                for offsetX in [-3.2, 1.8] {
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: w / 2 + offsetX - 1.6, y: cy - 3.3))
                    arrow.addLine(to: CGPoint(x: w / 2 + offsetX + 2.0, y: cy))
                    arrow.addLine(to: CGPoint(x: w / 2 + offsetX - 1.6, y: cy + 3.3))
                    context.stroke(arrow, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                }

            case .continuousBackward:
                // 两个向左实箭头
                for offsetX in [-1.8, 3.2] {
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: w / 2 + offsetX + 1.6, y: cy - 3.3))
                    arrow.addLine(to: CGPoint(x: w / 2 + offsetX - 2.0, y: cy))
                    arrow.addLine(to: CGPoint(x: w / 2 + offsetX + 1.6, y: cy + 3.3))
                    context.stroke(arrow, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: 18, height: 18)
    }
}

private struct PlaneSliderTrackView: View {
    let value: Double
    let lowerBound: Double
    let upperBound: Double
    let step: Double?
    let snapsToStep: Bool
    let accentColor: Color
    let onValueChange: @MainActor @Sendable (Double) -> Void
    let onDragEnded: @MainActor @Sendable () -> Void

    private var progress: Double {
        let span = upperBound - lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - lowerBound) / span, 0), 1)
    }

    private var tickFractions: [Double] {
        let span = upperBound - lowerBound
        guard span > 0, let step, step > 0 else { return [] }
        let count = Int((span / step).rounded(.down))
        // 连续型默认不显示分点；离散型或连续但步长较大时显示均分点
        let shouldShowTicks = snapsToStep || (step / span >= 0.05)
        guard shouldShowTicks, count >= 1, count <= 32 else { return [] }
        return (0...count).map { min(Double($0) * step / span, 1.0) }
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let thumbSize: CGFloat = 13
            let usableWidth = max(1, width - thumbSize)
            let thumbX = thumbSize / 2 + CGFloat(progress) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.14))
                    .frame(height: 3)

                Capsule()
                    .fill(accentColor)
                    .frame(width: max(3, thumbX), height: 3)

                ForEach(Array(tickFractions.enumerated()), id: \.offset) { _, fraction in
                    let x = thumbSize / 2 + CGFloat(fraction) * usableWidth
                    Circle()
                        .fill(fraction <= progress ? accentColor.opacity(0.85) : Color.primary.opacity(0.32))
                        .frame(width: 4, height: 4)
                        .position(x: x, y: geo.size.height / 2)
                }

                Circle()
                    .fill(Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                    .overlay(Circle().stroke(accentColor, lineWidth: 1.5))
                    .position(x: thumbX, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let fraction = min(max((gesture.location.x - thumbSize / 2) / usableWidth, 0), 1)
                        let nextValue = lowerBound + Double(fraction) * (upperBound - lowerBound)
                        onValueChange(nextValue)
                    }
                    .onEnded { _ in
                        onDragEnded()
                    }
            )
        }
        .frame(height: 16)
    }
}

private struct PlaneObjectVisibilityColorButton: View {
    let isVisible: Bool
    let color: CGColor
    let accessibilityLabel: String
    let accessibilityIdentifier: String
    let onToggleVisibility: @MainActor @Sendable () -> Void
    let onColorChange: @MainActor @Sendable (CGColor) -> Void

    @State private var showsColorPopover = false

    var body: some View {
        Button(action: onToggleVisibility) {
            Image(systemName: isVisible ? "circle.fill" : "circle")
                .foregroundStyle(Color(cgColor: color))
                .frame(width: 23, height: 24)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                showsColorPopover = true
            }
        )
        .contextMenu {
            Button("编辑颜色…") {
                showsColorPopover = true
            }
        }
        .popover(isPresented: $showsColorPopover, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 8) {
                Text("对象颜色")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(Array(PlaneWorkspaceModel.palette.enumerated()), id: \.offset) { _, swatch in
                        Button {
                            onColorChange(swatch)
                            showsColorPopover = false
                        } label: {
                            Circle()
                                .fill(Color(cgColor: swatch))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(cgColor: color) },
                        set: { newValue in
                            let cg = NSColor(newValue).usingColorSpace(.sRGB)?.cgColor ?? NSColor(newValue).cgColor
                            onColorChange(cg)
                        }
                    ), supportsOpacity: false)
                    .labelsHidden()
                }
            }
            .padding(10)
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private struct PlaneObjectNameView: View {
    let rawName: String
    let formulaLayout: CoreTextFormulaLayout?
    let fallbackLabel: String
    let onRename: @MainActor @Sendable (String) -> Void

    @State private var isRenaming = false
    @State private var draftName = ""

    var body: some View {
        Group {
            if let formulaLayout {
                let size = PlaneObjectFormulaSizing.inkSize(for: formulaLayout.plan.bounds.size)
                PlaneObjectFormulaDisplay(layout: formulaLayout)
                    .frame(width: max(18, min(68, size.width)), alignment: .leading)
            } else {
                Text(fallbackLabel)
                    .font(.callout)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            draftName = rawName
            isRenaming = true
        }
        .contextMenu {
            Button("重命名…") {
                draftName = rawName
                isRenaming = true
            }
        }
        .popover(isPresented: $isRenaming, arrowEdge: .bottom) {
            HStack(spacing: 6) {
                TextField("名称", text: $draftName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .onSubmit {
                        onRename(draftName)
                        isRenaming = false
                    }
                Button("确定") {
                    onRename(draftName)
                    isRenaming = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(10)
        }
    }
}

@MainActor
private enum PlaneFormulaLayoutHelper {
    private static let metrics: CoreTextFormulaLayoutMetrics? = {
        guard let font = try? CoreTextFormulaFont.xitsMath(size: 19) else { return nil }
        return CoreTextFormulaLayoutMetrics(font: font, revision: 1)
    }()
    private static let request = LayoutRequest(availableWidth: 400)
    private static var cache: [Formula: CoreTextFormulaLayout] = [:]

    static func layout(for formula: Formula) -> CoreTextFormulaLayout? {
        if let cached = cache[formula] { return cached }
        guard let metrics,
              let layout = try? metrics.makeLayout(using: {
                  try FormulaLayoutEngine.makePlan(for: formula, metrics: $0, request: request)
              }) else {
            return nil
        }
        if cache.count >= 256 { cache.removeAll(keepingCapacity: true) }
        cache[formula] = layout
        return layout
    }

    static func curveNameLayout(
        name: String,
        mode: PlaneCurveAuthoringMode,
        component: PlaneCurveAuthoringComponent
    ) -> CoreTextFormulaLayout? {
        guard isMathIdentifier(name) else { return nil }
        let nodes: [FormulaNode] = switch mode {
        case .explicit:
            [.symbol(name), .group(delimiter: .parentheses, content: [.symbol("x")])]
        case .polar:
            [.symbol(name), .group(delimiter: .parentheses, content: [.symbol("θ")])]
        case .parametric:
            [.subscripted(base: [.symbol(name)], script: [.symbol(component == .parametricX ? "x" : "y")])]
        }
        guard let formula = try? Formula(content: nodes) else { return nil }
        return layout(for: formula)
    }

    static func sliderNameLayout(_ name: String) -> CoreTextFormulaLayout? {
        guard isMathIdentifier(name),
              let formula = try? Formula(content: [.symbol(name)]) else { return nil }
        return layout(for: formula)
    }

    static func sliderValueLayout(_ value: Double) -> CoreTextFormulaLayout? {
        let formatted = String(format: "%.2f", abs(value) < 0.005 ? 0.0 : value)
        var nodes: [FormulaNode] = [.operation("=")]
        if formatted.hasPrefix("-") {
            nodes.append(.typedOperation(.subtract))
            nodes.append(.number(String(formatted.dropFirst())))
        } else {
            nodes.append(.number(formatted))
        }
        guard let formula = try? Formula(content: nodes) else { return nil }
        return layout(for: formula)
    }

    private static func isMathIdentifier(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.unicodeScalars.allSatisfy {
            ($0.value >= 65 && $0.value <= 90)
                || ($0.value >= 97 && $0.value <= 122)
                || ($0.value >= 48 && $0.value <= 57)
        }
    }
}

/// Render object formulas at a legible fixed normal size (19 pt × 0.82),
/// not at a size derived from the row width or the number of cases.
enum PlaneObjectFormulaSizing {
    static let scale: CGFloat = 0.82

    static func inkSize(for bounds: LayoutSize) -> CGSize {
        CGSize(width: max(2, ceil(bounds.width * scale) + 2),
               height: max(28, ceil(bounds.height * scale) + 4))
    }
}

private struct PlaneObjectFormulaDisplay: View {
    let layout: CoreTextFormulaLayout?
    var suffix: String? = nil

    var body: some View {
        Group {
            if let layout {
                let size = PlaneObjectFormulaSizing.inkSize(for: layout.plan.bounds.size)
                if #available(macOS 13, *) {
                    ViewThatFits(in: .horizontal) {
                        ink(layout, size: size)
                        scrollingInk(layout, size: size)
                    }
                } else {
                    scrollingInk(layout, size: size)
                }
            } else {
                Color.clear.frame(height: 28)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func scrollingInk(_ layout: CoreTextFormulaLayout, size: CGSize) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            ink(layout, size: size)
        }
        .frame(height: size.height)
    }

    private func ink(_ layout: CoreTextFormulaLayout, size: CGSize) -> some View {
        HStack(spacing: 2) {
            PlaneCommittedFormula(layout: layout, maxScale: PlaneObjectFormulaSizing.scale)
                .frame(width: size.width, height: size.height)
            if let suffix {
                Text(suffix)
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }
}

struct PlaneCommittedFormula: View {
    let layout: CoreTextFormulaLayout?
    var maxScale: CGFloat = 0.82

    var body: some View {
        SwiftUI.Canvas { context, size in
            guard let layout else { return }
            let bounds = layout.plan.bounds
            let width = max(1, bounds.size.width)
            let height = max(1, bounds.size.height)
            let scale = min(maxScale, min(size.width / width, size.height / height))
            guard scale.isFinite, scale > 0 else { return }
            context.withCGContext { cg in
                let ink = NSColor.labelColor.cgColor
                cg.translateBy(x: -bounds.minX * scale, y: (size.height + height * scale) / 2)
                cg.scaleBy(x: scale, y: -scale)
                try? CoreGraphicsFormulaRenderer().draw(
                    plan: layout.plan, resources: layout.fontResources, in: cg,
                    style: FormulaRenderStyle(glyphColor: ink, ruleColor: ink, caretColor: ink)
                )
            }
        }
        .accessibilityHidden(true)
    }
}

#endif
