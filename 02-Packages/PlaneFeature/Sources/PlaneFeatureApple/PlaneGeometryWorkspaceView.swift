#if canImport(SwiftUI) && canImport(AppKit)
import CanvasApple
import CanvasCore
import DocumentModel
import Formula
import Foundation
import Geometry
import MathSemantics
import PlaneFeature
import PlaneRegionLab
import SwiftUI

private enum PlaneGeometryCoordinateInputError: Error {
    case invalidFormat
}

/// Plane-side native text input; not a Formula expression or a new Geometry definition.
struct PlaneGeometryCircleCommand {
    let center: GeometryPointDefinition
    let through: GeometryPointDefinition

    private static let pattern = try! NSRegularExpression(
        pattern: #"\A(?:圆|[Cc][Ii][Rr][Cc][Ll][Ee])[ \t]*[（(][ \t]*[（(][ \t]*([+-]?[0-9]+(?:/[+-]?[0-9]+)?)[ \t]*[，,][ \t]*([+-]?[0-9]+(?:/[+-]?[0-9]+)?)[ \t]*[）)][ \t]*[，,][ \t]*[（(][ \t]*([+-]?[0-9]+(?:/[+-]?[0-9]+)?)[ \t]*[，,][ \t]*([+-]?[0-9]+(?:/[+-]?[0-9]+)?)[ \t]*[）)][ \t]*[）)]\z"#
    )

    init(_ input: String) throws {
        // Bound work before matching user input and parse all four coordinates before touching the document.
        guard input.utf8.count <= 256 else { throw PlaneGeometryCoordinateInputError.invalidFormat }
        let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = Self.pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) else {
            throw PlaneGeometryCoordinateInputError.invalidFormat
        }
        func coordinate(_ index: Int) throws -> ExactNumber {
            guard let range = Range(match.range(at: index), in: source) else {
                throw PlaneGeometryCoordinateInputError.invalidFormat
            }
            return try Self.parseExactCoordinate(String(source[range]))
        }
        center = .exact(FreePointDefinition(x: try coordinate(1), y: try coordinate(2)))
        through = .exact(FreePointDefinition(x: try coordinate(3), y: try coordinate(4)))
    }

    /// A deliberately narrow projection. Only an explicit command name and exact
    /// coordinate notation may reach the existing Plane geometry parser.
    static func hasFormulaPrefix(_ formula: Formula, starting: Bool = false) -> Bool {
        var name = ""
        var cursor = formula.content.startIndex
        while cursor < formula.content.endIndex, case .symbol(let text) = formula.content[cursor] {
            guard text.utf8.count <= 6 - name.utf8.count else { return false }
            name += text
            cursor += 1
        }
        guard name == "圆" || name.lowercased() == "circle" else { return false }
        let suffix = formula.content.dropFirst(cursor)
        if starting, suffix.isEmpty { return true }
        guard suffix.first == .operation("(") else { return false }
        if starting, suffix.count == 1 { return true }
        return suffix.dropFirst().first == .operation("(")
    }

    static func awaitsSecondOpen(_ formula: Formula, caret: FormulaPosition?) -> Bool {
        guard formula.content.last == .operation("("),
              hasFormulaPrefix(formula, starting: true), !hasFormulaPrefix(formula),
              let caret, caret.address.path.isEmpty else { return false }
        return caret.address.location == .sequenceGap(formula.content.count)
    }

    init(formula: Formula) throws {
        guard Self.hasFormulaPrefix(formula) else { throw PlaneGeometryCoordinateInputError.invalidFormat }
        var text = ""
        var visited = 0
        func append(_ nodes: [FormulaNode], depth: Int) throws {
            guard depth <= 5 else { throw PlaneGeometryCoordinateInputError.invalidFormat }
            for node in nodes {
                visited += 1
                guard visited <= 256 else { throw PlaneGeometryCoordinateInputError.invalidFormat }
                switch node {
                case .symbol(let value), .number(let value):
                    guard value.utf8.count <= 256 - text.utf8.count else {
                        throw PlaneGeometryCoordinateInputError.invalidFormat
                    }
                    text += value
                case .operation(let op) where ["(", ")", ",", "/"].contains(op): text += op
                case .typedOperation(.add): text += "+"
                case .typedOperation(.subtract): text += "-"
                case .group(delimiter: .parentheses, content: let content):
                    text += "("
                    try append(content, depth: depth + 1)
                    text += ")"
                case .fraction(let numerator, let denominator):
                    try append(numerator, depth: depth + 1)
                    text += "/"
                    try append(denominator, depth: depth + 1)
                default: throw PlaneGeometryCoordinateInputError.invalidFormat
                }
                guard text.utf8.count <= 256 else { throw PlaneGeometryCoordinateInputError.invalidFormat }
            }
        }
        try append(formula.content, depth: 0)
        try self.init(text)
    }

    static func parseExactCoordinate(_ text: String) throws -> ExactNumber {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 1, let numerator = Int64(parts[0]) {
            return try ExactNumber(numerator: numerator)
        }
        if parts.count == 2, let numerator = Int64(parts[0]), let denominator = Int64(parts[1]) {
            return try ExactNumber(numerator: numerator, denominator: denominator)
        }
        throw PlaneGeometryCoordinateInputError.invalidFormat
    }
}

/// The existing Geometry text field also accepts a bounded axis inequality for a preview.
struct PlaneGeometryAxisCutCommand {
    let condition: Condition

    private static let pattern = try! NSRegularExpression(
        pattern: #"\A([xy])[ \t]*(<=|>=|≤|≥|<|>)[ \t]*([+-]?[0-9]+(?:/[+-]?[0-9]+)?)\z"#
    )

    init(_ text: String) throws {
        guard text.utf8.count <= 256 else { throw PlaneGeometryCoordinateInputError.invalidFormat }
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = Self.pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let axisRange = Range(match.range(at: 1), in: source),
              let signRange = Range(match.range(at: 2), in: source),
              let valueRange = Range(match.range(at: 3), in: source) else {
            throw PlaneGeometryCoordinateInputError.invalidFormat
        }
        let (scope, axis) = try SymbolScope().addingDeclaration(named: String(source[axisRange]))
        let variable = Expr.symbol(try scope.symbol(for: axis))
        let value = Expr.number(try PlaneGeometryCircleCommand.parseExactCoordinate(String(source[valueRange])))
        switch source[signRange] {
        case "<": condition = .comparison(.lessThan, variable, value)
        case "<=", "≤": condition = .comparison(.lessThanOrEqual, variable, value)
        case ">": condition = .comparison(.greaterThan, variable, value)
        case ">=", "≥": condition = .comparison(.greaterThanOrEqual, variable, value)
        default: throw PlaneGeometryCoordinateInputError.invalidFormat
        }
    }
}

struct PlaneGeometryHalfPlaneCommand {
    let cut: PlaneWorkspaceRegion.GeometryCut

    init(_ source: String) throws {
        // Preserve the exact scalar syntax and range already accepted for axis cuts.
        if let axis = try? PlaneGeometryAxisCutCommand(source),
           let cut = PlaneWorkspaceRegion.GeometryCut(condition: axis.condition) {
            self.cut = cut
        } else if let cut = PlaneWorkspaceRegion.GeometryCut(affineText: source) {
            self.cut = cut
        } else {
            throw PlaneGeometryCoordinateInputError.invalidFormat
        }
    }
}

private enum PlaneGeometryPointRole: Equatable {
    case center
    case through

    var label: String { self == .center ? "A" : "B" }
}

/// First product-facing exact Geometry workflow: author A/B and circle C, then inspect both views.
struct PlaneGeometryWorkspaceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Binding private var session: PlaneGeometryDocumentArchiveSession
    private let onClose: (() -> Void)?
    private let destination: PlaneGeometryToolDestination
    @State private var centerX = "0"
    @State private var centerY = "0"
    @State private var throughX = "3"
    @State private var throughY = "4"
    @State private var centerXErrorBound = ""
    @State private var centerYErrorBound = ""
    @State private var throughXErrorBound = ""
    @State private var throughYErrorBound = ""
    @State private var selectedCircleID: EntityID?
    @State private var selectedPointID: EntityID?
    @State private var selectedPointX = ""
    @State private var selectedPointY = ""
    @State private var selectedPointXErrorBound = ""
    @State private var selectedPointYErrorBound = ""
    @State private var selectedPointUsesApproximateCoordinates = false
    @State private var message: String?
    @State private var panPreviews: [Int: CGSize] = [:]
    @State private var zoomPreviews: [Int: CGFloat] = [:]
    @State private var pointDragPreviews: [Int: PlaneGeometryPointDragPreview] = [:]
    @State private var dragCancellationTracker = PlaneCanvasDragCancellationTracker()
    @GestureState private var activeDragViewIndex: Int?
    @State private var useApproximateCoordinates = false
    @State private var circleCommandText = ""
    @State private var halfPlaneCut: PlaneGeometryHalfPlaneCommand?
    @FocusState private var circleCommandFocused: Bool
    @FocusState private var coordinateFocus: CoordinateField?

    private enum CoordinateField: Hashable { case centerX, centerY, throughX, throughY }

    init(
        session: Binding<PlaneGeometryDocumentArchiveSession>,
        destination: PlaneGeometryToolDestination = .workspace,
        onClose: (() -> Void)? = nil
    ) {
        self._session = session
        self.destination = destination
        self.onClose = onClose
    }

    static func makeEmptySession() throws -> PlaneGeometryDocumentArchiveSession {
        let viewport = viewport()
        let first = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
            viewport: viewport,
            pointDisplayInstances: [:],
            circleDisplayInstances: [:]
        )
        let second = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(viewIdentity: UUID(), revision: 0),
            viewport: viewport,
            pointDisplayInstances: [:],
            circleDisplayInstances: [:]
        )
        return try PlaneGeometryDocumentArchiveAdmission.makeEmptySession(firstView: first, secondView: second)
    }

    private static func viewport() -> CanvasCartesianViewport {
        CanvasCartesianViewport(
            xRange: try! CanvasRange(lowerBound: -5, upperBound: 5),
            yRange: try! CanvasRange(lowerBound: -5, upperBound: 5),
            size: try! CanvasSize(width: 360, height: 300)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("二维几何").font(.title2.weight(.semibold))
                    Text(useApproximateCoordinates
                         ? "近似坐标 · \(approximateErrorBoundSummary) · 双视图预览"
                         : "精确坐标 · A/B 引用 · 双视图")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("撤销") { undo() }
                    .disabled(!session.canUndo)
                Button("重做") { redo() }
                    .disabled(!session.canRedo)
                if circleCommandFocused || coordinateFocus != nil {
                    Button("完成") { closeWorkspace() }
                } else {
                    Button("完成") { closeWorkspace() }
                        .keyboardShortcut(.defaultAction)
                }
            }

            HStack(spacing: 10) {
                Text("当前构造").font(.caption).foregroundStyle(.secondary)
                Picker("当前构造", selection: $selectedCircleID) {
                    Text("新建构造").tag(Optional<EntityID>.none)
                    ForEach(Array(session.current.content.geometry.circles.enumerated()), id: \.element.id) { index, circle in
                        Text("圆构造 \(index + 1)").tag(Optional(circle.id))
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                Button("创建圆") { createConstruction() }
                    .accessibilityIdentifier("plane-geometry-add-construction")
                Menu("圆操作") {
                    Button("删除构造及未共享点", role: .destructive) {
                        deleteSelectedCircleConstruction()
                    }
                    .accessibilityIdentifier("plane-geometry-delete-circle-construction")
                    Button("删除所选圆（保留点）", role: .destructive) {
                        deleteSelectedCircle()
                    }
                    .accessibilityIdentifier("plane-geometry-delete-selected-circle")
                }
                .disabled(selectedCircle == nil)
            }

            TextField("精确作圆：圆((0,0),(3,4))；选圆后输入 x+y≤1 预览交集", text: $circleCommandText)
                .textFieldStyle(.roundedBorder)
                .focused($circleCommandFocused)
                .onSubmit { submitCircleCommand() }
                .accessibilityIdentifier("plane-geometry-circle-command")
                .accessibilityLabel("几何命令输入")
                .accessibilityHint("输入圆((0,0),(3,4)) 作圆，或选圆后输入 x+y≤1 预览交集。空输入按回车清除。")

            if halfPlaneCut != nil {
                Text(diskPreviewStatus)
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("plane-geometry-region-preview-status")
            }

            HStack(spacing: 8) {
                Text("点对象").font(.caption).foregroundStyle(.secondary)
                Picker("点对象", selection: $selectedPointID) {
                    Text("无点对象").tag(Optional<EntityID>.none)
                    ForEach(Array(session.current.content.geometry.points.enumerated()), id: \.element.id) { index, point in
                        Text(pointObjectLabel(point, index: index)).tag(Optional(point.id))
                    }
                }
                .labelsHidden()
                .frame(width: 210)
                .accessibilityIdentifier("plane-geometry-point-selection")
                Picker("点坐标类型", selection: $selectedPointUsesApproximateCoordinates) {
                    Text("精确").tag(false)
                    Text("近似").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
                .disabled(selectedPoint == nil)
                coordinateField("x", text: $selectedPointX)
                    .disabled(selectedPoint == nil)
                coordinateField("y", text: $selectedPointY)
                    .disabled(selectedPoint == nil)
                if selectedPointUsesApproximateCoordinates {
                    coordinateField("x 误差", text: $selectedPointXErrorBound)
                        .disabled(selectedPoint == nil)
                    coordinateField("y 误差", text: $selectedPointYErrorBound)
                        .disabled(selectedPoint == nil)
                }
                Button("更新点") { updateSelectedPoint() }
                    .disabled(selectedPoint == nil)
                    .accessibilityIdentifier("plane-geometry-update-selected-point")
                Button("删除点", role: .destructive) { deleteSelectedPoint() }
                    .disabled(selectedPoint == nil)
                    .accessibilityIdentifier("plane-geometry-delete-selected-point")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    let hasCenterPoint = point(for: .center) != nil
                    let hasThroughPoint = point(for: .through) != nil
                    Picker("坐标类型", selection: $useApproximateCoordinates) {
                        Text("精确").tag(false)
                        Text("近似").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                    coordinateField("Aₓ", text: $centerX)
                            .focused($coordinateFocus, equals: .centerX)
                        .disabled(selectedCircle != nil && !hasCenterPoint)
                    coordinateField("Aᵧ", text: $centerY)
                            .focused($coordinateFocus, equals: .centerY)
                        .disabled(selectedCircle != nil && !hasCenterPoint)
                    coordinateField("Bₓ", text: $throughX)
                            .focused($coordinateFocus, equals: .throughX)
                        .disabled(selectedCircle != nil && !hasThroughPoint)
                    coordinateField("Bᵧ", text: $throughY)
                            .focused($coordinateFocus, equals: .throughY)
                        .disabled(selectedCircle != nil && !hasThroughPoint)
                    if selectedCircle != nil {
                        Button("更新 A") {
                            updatePoint(role: .center, x: centerX, y: centerY,
                                        xErrorBound: centerXErrorBound, yErrorBound: centerYErrorBound)
                        }
                        .disabled(!hasCenterPoint)
                        if !hasCenterPoint {
                            Text("A 已删除 · C 引用失联")
                                .font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("plane-geometry-missing-center-point")
                        }
                        if hasThroughPoint {
                            Button("更新 B") {
                                updatePoint(role: .through, x: throughX, y: throughY,
                                            xErrorBound: throughXErrorBound, yErrorBound: throughYErrorBound)
                            }
                            Button("删除 B") { deleteThroughPoint() }
                        } else {
                            Text("B 已删除 · C 引用失联")
                                .font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("plane-geometry-missing-through-point")
                        }
                    }
                }

                if useApproximateCoordinates {
                    HStack(spacing: 8) {
                        Text("用户给定绝对误差上界（与坐标同单位；留空 = 未知）")
                            .font(.caption).foregroundStyle(.secondary)
                            .help("误差上界由作者输入并随坐标保存；不会由绘图预览自动估计。")
                        coordinateField("Aₓ误差", text: $centerXErrorBound)
                            .disabled(selectedCircle != nil && point(for: .center) == nil)
                        coordinateField("Aᵧ误差", text: $centerYErrorBound)
                            .disabled(selectedCircle != nil && point(for: .center) == nil)
                        coordinateField("Bₓ误差", text: $throughXErrorBound)
                            .disabled(selectedCircle != nil && point(for: .through) == nil)
                        coordinateField("Bᵧ误差", text: $throughYErrorBound)
                            .disabled(selectedCircle != nil && point(for: .through) == nil)
                    }
                }
            }

            HStack(spacing: 12) {
                geometryView(at: 0, title: "视图 1")
                geometryView(at: 1, title: "视图 2")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("plane-geometry-status")
            }
        }
        .padding(20)
        .frame(minWidth: 800, minHeight: 460)
        .onAppear {
            applyToolDestination()
            reconcilePointSelection()
            loadSelectedPointCoordinates()
        }
        .onChange(of: destination) { _ in applyToolDestination() }
        .onChange(of: selectedCircleID) { _ in
            halfPlaneCut = nil
            for index in Array(pointDragPreviews.keys) { cancelCanvasDragPreview(view: index) }
            loadPointCoordinates()
        }
        .onChange(of: selectedPointID) { _ in
            loadSelectedPointCoordinates()
        }
        .onChange(of: activeDragViewIndex) { newValue in
            if let newValue {
                dragCancellationTracker.gestureBegan(in: newValue)
            }
            guard newValue == nil else { return }
            for endedView in Array(pointDragPreviews.keys) {
                cancelCanvasDragPreview(view: endedView)
                dragCancellationTracker.cancel(in: endedView)
            }
            for endedView in Array(panPreviews.keys) {
                if panPreviews[endedView] != .zero {
                    dragCancellationTracker.cancel(in: endedView)
                    message = "画布平移已取消；视口与文档内容未改变。"
                }
                panPreviews[endedView] = .zero
            }
        }
        .onExitCommand(perform: cancelCanvasGestureOrDismiss)
    }

    private func applyToolDestination() {
        if destination == .workspace {
            reconcileSelection()
            loadPointCoordinates()
            return
        }
        selectedCircleID = nil
        useApproximateCoordinates = false
        centerX = "0"; centerY = "0"
        throughX = "3"; throughY = "4"
        centerXErrorBound = ""; centerYErrorBound = ""
        throughXErrorBound = ""; throughYErrorBound = ""
        circleCommandFocused = false
        coordinateFocus = .centerX
        message = "A 是圆心，B 是圆经过的点。填好坐标后点「创建圆」。"
    }

    private func coordinateField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 76)
            .accessibilityLabel(label)
    }

    private func loadPointCoordinates() {
        var hasApproximatePoint = false
        if let point = point(for: .center) {
            centerX = coordinateText(point.definition, axis: 0)
            centerY = coordinateText(point.definition, axis: 1)
            centerXErrorBound = errorBoundText(point.definition, axis: 0)
            centerYErrorBound = errorBoundText(point.definition, axis: 1)
            hasApproximatePoint = point.approximateDefinition != nil
        }
        if let point = point(for: .through) {
            throughX = coordinateText(point.definition, axis: 0)
            throughY = coordinateText(point.definition, axis: 1)
            throughXErrorBound = errorBoundText(point.definition, axis: 0)
            throughYErrorBound = errorBoundText(point.definition, axis: 1)
            hasApproximatePoint = hasApproximatePoint || point.approximateDefinition != nil
        }
        if selectedCircle != nil { useApproximateCoordinates = hasApproximatePoint }
    }

    private func point(for role: PlaneGeometryPointRole) -> GeometryPoint<EntityID>? {
        guard let circle = selectedCircle else { return nil }
        let reference = role == .center ? circle.definition.center : circle.definition.through
        return session.current.content.geometry.points.first { $0.id == reference.key }
    }

    private var selectedPoint: GeometryPoint<EntityID>? {
        guard let selectedPointID else { return nil }
        return session.current.content.geometry.points.first { $0.id == selectedPointID }
    }

    private func pointObjectLabel(_ point: GeometryPoint<EntityID>, index: Int) -> String {
        "点 \(index + 1) · (\(coordinateText(point.definition, axis: 0)), \(coordinateText(point.definition, axis: 1)))"
    }

    private func reconcilePointSelection() {
        let points = session.current.content.geometry.points
        if let selectedPointID, points.contains(where: { $0.id == selectedPointID }) { return }
        selectedPointID = points.first?.id
    }

    private func loadSelectedPointCoordinates() {
        guard let point = selectedPoint else {
            selectedPointX = ""
            selectedPointY = ""
            selectedPointXErrorBound = ""
            selectedPointYErrorBound = ""
            selectedPointUsesApproximateCoordinates = false
            return
        }
        selectedPointX = coordinateText(point.definition, axis: 0)
        selectedPointY = coordinateText(point.definition, axis: 1)
        selectedPointXErrorBound = errorBoundText(point.definition, axis: 0)
        selectedPointYErrorBound = errorBoundText(point.definition, axis: 1)
        selectedPointUsesApproximateCoordinates = point.approximateDefinition != nil
    }

    private func updateSelectedPoint() {
        guard let point = selectedPoint else {
            message = "没有选中的点对象，未提交坐标。"
            return
        }
        do {
            let definition: GeometryPointDefinition
            if selectedPointUsesApproximateCoordinates {
                let previous = point.approximateDefinition
                definition = .approximate(ApproximateFreePointDefinition(
                    x: try parseApproximateCoordinate(
                        selectedPointX,
                        errorBound: selectedPointXErrorBound,
                        localSymbolSlot: previous?.x.localSymbolSlot
                    ),
                    y: try parseApproximateCoordinate(
                        selectedPointY,
                        errorBound: selectedPointYErrorBound,
                        localSymbolSlot: previous?.y.localSymbolSlot
                    )
                ))
            } else {
                definition = .exact(FreePointDefinition(
                    x: try parseExactCoordinate(selectedPointX),
                    y: try parseExactCoordinate(selectedPointY)
                ))
            }
            let oldRevision = session.current.revision
            let committed = try session.updatePoint(
                point.id,
                definition: definition,
                basedOn: oldRevision
            )
            loadSelectedPointCoordinates()
            let outcome = committed.revision == oldRevision ? "坐标未变化。" : "坐标已更新。"
            message = "点对象 #\(pointIndex(point.id) + 1)：\(outcome)\(selectedPointUsesApproximateCoordinates ? " 近似误差：\(approximateErrorSummary(for: definition))。" : " 精确有理坐标已提交。")"
        } catch {
            message = selectedPointUsesApproximateCoordinates
                ? "点坐标未提交，请输入有限十进制近似值：\(error.localizedDescription)"
                : "点坐标未提交，请输入整数或分数（如 3/2）：\(error.localizedDescription)"
        }
    }

    private func deleteSelectedPoint() {
        guard let point = selectedPoint else {
            message = "没有选中的点对象，未执行删除。"
            return
        }
        let oldViews = session.current.content.views
        do {
            func removingPointBinding(from view: PlaneGeometryCanvasViewRequest) throws -> PlaneGeometryCanvasViewRequest {
                let (nextRevision, overflow) = view.viewConfigurationBasis.revision.addingReportingOverflow(1)
                guard !overflow else {
                    throw PlaneGeometryDocumentError.viewRevisionOverflow(view.viewConfigurationBasis.viewIdentity)
                }
                var pointInstances = view.pointDisplayInstances
                pointInstances.removeValue(forKey: point.id)
                return PlaneGeometryCanvasViewRequest(
                    viewConfigurationBasis: CanvasViewConfigurationBasis(
                        viewIdentity: view.viewConfigurationBasis.viewIdentity,
                        revision: nextRevision
                    ),
                    viewport: view.viewport,
                    pointDisplayInstances: pointInstances,
                    circleDisplayInstances: view.circleDisplayInstances
                )
            }
            let first = try removingPointBinding(from: oldViews[0])
            let second = try removingPointBinding(from: oldViews[1])
            _ = try session.removePoint(
                point.id,
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            reconcilePointSelection()
            loadSelectedPointCoordinates()
            reconcileSelection()
            loadPointCoordinates()
            message = "已删除所选点对象；依赖它的圆保留原引用并显示失联。可撤销恢复。"
        } catch {
            message = "删除点对象未提交：\(error.localizedDescription)"
        }
    }

    private func pointIndex(_ id: EntityID) -> Int {
        session.current.content.geometry.points.firstIndex { $0.id == id } ?? 0
    }

    private var selectedCircle: GeometryCircle<EntityID>? {
        guard let selectedCircleID else { return nil }
        return session.current.content.geometry.circles.first { $0.id == selectedCircleID }
    }

    private func reconcileSelection() {
        let circles = session.current.content.geometry.circles
        if let selectedCircleID, circles.contains(where: { $0.id == selectedCircleID }) { return }
        selectedCircleID = circles.first?.id
    }

    private func coordinateText(_ value: ExactNumber) -> String {
        value.denominator == 1 ? String(value.numerator) : "\(value.numerator)/\(value.denominator)"
    }

    private func coordinateText(_ definition: GeometryPointDefinition, axis: Int) -> String {
        switch definition {
        case .exact(let exact): return coordinateText(axis == 0 ? exact.x : exact.y)
        case .approximate(let approximate):
            return String(axis == 0 ? approximate.x.representative : approximate.y.representative)
        }
    }

    private func errorBoundText(_ definition: GeometryPointDefinition, axis: Int) -> String {
        guard case .approximate(let approximate) = definition else { return "" }
        let coordinate = axis == 0 ? approximate.x : approximate.y
        return coordinate.uncertainty.absoluteErrorBound.map { String($0) } ?? ""
    }

    private var approximateErrorBoundSummary: String {
        let includesThroughPoint = selectedCircle == nil || point(for: .through) != nil
        let values = includesThroughPoint
            ? [centerXErrorBound, centerYErrorBound, throughXErrorBound, throughYErrorBound]
            : [centerXErrorBound, centerYErrorBound]
        let enteredCount = values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        if enteredCount == values.count { return "误差上界输入完整" }
        if enteredCount > 0 { return "误差上界已输入 \(enteredCount)/\(values.count) 项" }
        return "未输入误差上界"
    }

    private func parseExactCoordinate(_ text: String) throws -> ExactNumber {
        try PlaneGeometryCircleCommand.parseExactCoordinate(text)
    }

    private func updatePoint(
        role: PlaneGeometryPointRole,
        x: String,
        y: String,
        xErrorBound: String,
        yErrorBound: String
    ) {
        guard let point = point(for: role) else {
            message = "点 \(role.label) 已不存在，未提交坐标。"
            return
        }
        do {
            let definition: GeometryPointDefinition
            if useApproximateCoordinates {
                let previous = point.approximateDefinition
                let xValue = try parseApproximateCoordinate(
                    x, errorBound: xErrorBound, localSymbolSlot: previous?.x.localSymbolSlot
                )
                let yValue = try parseApproximateCoordinate(
                    y, errorBound: yErrorBound, localSymbolSlot: previous?.y.localSymbolSlot
                )
                definition = .approximate(ApproximateFreePointDefinition(x: xValue, y: yValue))
            } else {
                definition = .exact(FreePointDefinition(x: try parseExactCoordinate(x), y: try parseExactCoordinate(y)))
            }
            let oldRevision = session.current.revision
            let committed = try session.updatePoint(point.id, definition: definition, basedOn: oldRevision)
            let approximateStatus = approximateErrorSummary(for: definition)
            loadPointCoordinates()
            if selectedPointID == point.id { loadSelectedPointCoordinates() }
            let updateMessage = committed.revision == oldRevision
                ? "点 \(role.label) 坐标未变化。"
                : useApproximateCoordinates
                    ? "点 \(role.label) 已按近似坐标更新（\(approximateStatus)）；"
                    : "点 \(role.label) 已按精确有理坐标更新；"
            message = [updateMessage, circleSemanticStatus()].compactMap { $0 }.joined(separator: " ")
        } catch {
            message = useApproximateCoordinates
                ? "坐标未提交，请输入有限十进制近似值：\(error.localizedDescription)"
                : "坐标未提交，请输入整数或分数（如 3/2）：\(error.localizedDescription)"
        }
    }

    private func circleSemanticStatus() -> String? {
        guard let circle = selectedCircle,
              let evaluation = try? session.current.content.geometry.evaluateCircle(circle.id) else {
            return nil
        }
        switch evaluation.state {
        case .regularCircle:
            return "圆 C 已证明为正半径圆。"
        case .degenerateZeroRadius:
            return "圆 C 因 A、B 重合退化为零半径点。"
        case .missingReference:
            return "圆 C 引用的点已删除，当前为失联状态。"
        case .classificationUnknown:
            return "圆 C 的退化分类未知，仅按代表值预览。"
        case .undefinedCoordinate:
            return "圆 C 的坐标未定义。"
        case .unsupported:
            return "圆 C 的当前定义不受支持。"
        }
    }

    private func approximateErrorSummary(for definition: GeometryPointDefinition) -> String {
        guard case .approximate(let approximate) = definition else { return "精确坐标" }
        let knownBounds = [approximate.x.uncertainty.absoluteErrorBound,
                           approximate.y.uncertainty.absoluteErrorBound].compactMap { $0 }.count
        switch knownBounds {
        case 2: return "两个轴的绝对误差上界已记录"
        case 1: return "仅一个轴的绝对误差上界已记录"
        default: return "误差上界未知"
        }
    }

    private func parseApproximateCoordinate(
        _ text: String,
        errorBound: String = "",
        localSymbolSlot: UUID? = nil
    ) throws -> ApproximatePlanarCoordinate {
        try PlaneApproximateCoordinateInput.parse(
            representative: text,
            absoluteErrorBound: errorBound,
            localSymbolSlot: localSymbolSlot ?? UUID()
        )
    }

    @ViewBuilder
    private func geometryView(at index: Int, title: String) -> some View {
        let content = session.current.content
        let request = content.views[index]
        let preview = pointDragPreviews[index]
        let previewCircleDisplayID = selectedCircleID.flatMap { request.circleDisplayInstances[$0] }
        let geometryForDisplay = geometryForDisplay(
            from: content.geometry,
            revision: session.current.revision.rawValue,
            preview: preview
        )
        let presentation = try? PlaneGeometryCanvasProjection.makePresentation(
            from: geometryForDisplay,
            sourceRevision: session.current.revision.rawValue,
            viewConfigurationBasis: request.viewConfigurationBasis,
            viewport: request.viewport,
            pointDisplayInstances: request.pointDisplayInstances,
            circleDisplayInstances: request.circleDisplayInstances
        )
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text("点击选择点 · 拖动点移动 · 拖动空白处平移 · 捏合缩放")
                    .font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                if let circle = selectedCircle {
                    let isDisplayed = request.circleDisplayInstances[circle.id] != nil
                    Button(isDisplayed ? "隐藏所选圆" : "显示所选圆") {
                        toggleCircleDisplay(circle.id, view: index)
                    }
                    .accessibilityIdentifier("plane-geometry-circle-display-\(index)")
                }
                Button("−") { zoom(view: index, scale: 0.8) }
                    .accessibilityLabel("缩小\(title)")
                    .accessibilityIdentifier("plane-geometry-zoom-out-\(index)")
                Button("＋") { zoom(view: index, scale: 1.25) }
                    .accessibilityLabel("放大\(title)")
                    .accessibilityIdentifier("plane-geometry-zoom-in-\(index)")
                Button("重置") { reset(view: index) }
                    .accessibilityIdentifier("plane-geometry-zoom-reset-\(index)")
            }
            PlaneGeometryCanvasSurface(
                presentation: presentation,
                region: previewCircleDisplayID != nil && preview == nil ? diskPreview : nil,
                regionCircleDisplayID: previewCircleDisplayID,
                viewport: request.viewport,
                previewOffset: panPreviews[index] ?? .zero,
                previewScale: zoomPreviews[index] ?? 1
            )
                .id(session.current.revision.rawValue)
                .frame(width: 360, height: 300)
                .background(Color(nsColor: CalculatorCanvasPalette.background(isDark: colorScheme == .dark)))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.gray.opacity(0.25)))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($activeDragViewIndex) { _, state, _ in state = index }
                        .onChanged { value in
                            guard hypot(value.translation.width, value.translation.height) >= 4 else { return }
                            updateCanvasDragPreview(value, view: index, presentation: presentation)
                        }
                        .onEnded { value in
                            guard hypot(value.translation.width, value.translation.height) >= 4 else {
                                selectCanvasPoint(
                                    at: CanvasPoint(x: Double(value.startLocation.x), y: Double(value.startLocation.y)),
                                    view: index,
                                    presentation: presentation
                                )
                                panPreviews[index] = .zero
                                return
                            }
                            finishCanvasDrag(
                                view: index,
                                translation: CanvasPoint(x: value.translation.width, y: value.translation.height)
                            )
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { zoomPreviews[index] = $0 }
                        .onEnded { value in
                            zoomPreviews[index] = 1
                            zoom(view: index, scale: Double(value))
                        }
                )
                .accessibilityIdentifier("plane-geometry-canvas-\(index)")
        }
    }

    private func geometryForDisplay(
        from content: GeometryContent<EntityID>,
        revision: UInt64,
        preview: PlaneGeometryPointDragPreview?
    ) -> GeometryContent<EntityID> {
        guard let preview, preview.hit.sourceRevision == revision,
              let candidate = try? content.updatingPoint(
                  preview.hit.pointID,
                  definition: preview.definition
              ) else {
            return content
        }
        return candidate
    }

    private func updateCanvasDragPreview(
        _ value: DragGesture.Value,
        view index: Int,
        presentation: CanvasGeometryPresentation?
    ) {
        if pointDragPreviews[index] == nil,
           let presentation,
           let hit = PlaneGeometryPointDragMapping.hitTestNearestPoint(
               at: CanvasPoint(x: Double(value.startLocation.x), y: Double(value.startLocation.y)),
               in: presentation
           ) {
            guard dragBasisIsCurrent(hit, view: index),
                  let point = session.current.content.geometry.points.first(where: { $0.id == hit.pointID }),
                  session.current.content.views[index].pointDisplayInstances[hit.pointID]
                    == hit.displayInstanceIdentifier else {
                panPreviews[index] = .zero
                message = "拖动命中来自过期画面；已取消，不会按空白处平移重新解释。"
                return
            }
            selectedPointID = point.id
            loadSelectedPointCoordinates()
            do {
                let definition = try PlaneGeometryPointDragMapping.definition(
                    at: CanvasPoint(x: Double(value.location.x), y: Double(value.location.y)),
                    in: presentation.viewport,
                    preserving: point.definition
                )
                pointDragPreviews[index] = PlaneGeometryPointDragPreview(
                    hit: hit,
                    originalDefinition: point.definition,
                    definition: definition
                )
            } catch {
                panPreviews[index] = .zero
                message = "屏幕坐标无法映射为有限数学坐标，拖动预览已取消。"
                return
            }
        }

        if let preview = pointDragPreviews[index] {
            guard dragBasisIsCurrent(preview.hit, view: index),
                  session.current.content.geometry.points.contains(where: { $0.id == preview.hit.pointID }) else {
                pointDragPreviews[index] = nil
                panPreviews[index] = .zero
                message = "拖动依据已变化，已取消该点的预览。"
                return
            }
            do {
                let viewport = session.current.content.views[index].viewport
                let definition = try PlaneGeometryPointDragMapping.definition(
                    at: CanvasPoint(x: Double(value.location.x), y: Double(value.location.y)),
                    in: viewport,
                    preserving: preview.originalDefinition
                )
                pointDragPreviews[index] = preview.replacingDefinition(definition)
                panPreviews[index] = .zero
                message = "正在预览所选点的屏幕拖动；松开提交，取消手势会回滚。"
            } catch {
                pointDragPreviews[index] = nil
                message = "屏幕坐标无法映射为有限数学坐标，拖动预览已取消。"
            }
        } else {
            panPreviews[index] = value.translation
        }
    }

    private func selectCanvasPoint(
        at screenPoint: CanvasPoint,
        view index: Int,
        presentation: CanvasGeometryPresentation?
    ) {
        guard let presentation,
              let hit = PlaneGeometryPointDragMapping.hitTestNearestPoint(
                  at: screenPoint,
                  in: presentation
              ) else { return }
        guard dragBasisIsCurrent(hit, view: index),
              session.current.content.geometry.points.contains(where: { $0.id == hit.pointID }),
              session.current.content.views[index].pointDisplayInstances[hit.pointID] == hit.displayInstanceIdentifier else {
            message = "点命中来自过期画面，请在当前画布中重新选择。"
            return
        }
        selectedPointID = hit.pointID
        loadSelectedPointCoordinates()
        message = "已从视图 \(index + 1) 选择点对象 #\(pointIndex(hit.pointID) + 1)；两个视图共享该点身份。"
    }

    private func finishCanvasDrag(view index: Int, translation: CanvasPoint) {
        panPreviews[index] = .zero
        if dragCancellationTracker.finish(in: index) {
            pointDragPreviews[index] = nil
            message = "画布手势已取消；文档坐标与历史记录未改变。"
            return
        }
        guard let preview = pointDragPreviews.removeValue(forKey: index) else {
            pan(view: index, delta: translation)
            return
        }
        guard dragBasisIsCurrent(preview.hit, view: index),
              session.current.content.geometry.points.contains(where: { $0.id == preview.hit.pointID }),
              session.current.content.views[index].pointDisplayInstances[preview.hit.pointID]
                == preview.hit.displayInstanceIdentifier else {
            message = "拖动命中的点、展示实例或视图已变化；未提交旧画面上的坐标。"
            return
        }

        let oldRevision = session.current.revision
        do {
            let committed = try session.updatePoint(
                preview.hit.pointID,
                definition: preview.definition,
                basedOn: oldRevision
            )
            loadPointCoordinates()
            if selectedPointID == preview.hit.pointID { loadSelectedPointCoordinates() }
            message = committed.revision == oldRevision
                ? "所选点未移动，未新增历史记录。"
                : "已提交所选点的近似屏幕拖动；两视图从同一文档 revision 更新，坐标误差未知。"
        } catch {
            message = "点对象拖动未提交：\(error.localizedDescription)"
        }
    }

    private func cancelCanvasDragPreview(view index: Int) {
        guard pointDragPreviews.removeValue(forKey: index) != nil else {
            panPreviews[index] = .zero
            return
        }
        panPreviews[index] = .zero
        message = "点对象拖动已取消；已提交坐标与历史记录未改变。"
    }

    private func cancelCanvasGestureOrDismiss() {
        guard let index = activeDragViewIndex else {
            closeWorkspace()
            return
        }
        dragCancellationTracker.cancel(in: index)
        if pointDragPreviews[index] != nil {
            cancelCanvasDragPreview(view: index)
        } else {
            panPreviews[index] = .zero
            message = "画布手势已取消；文档坐标与历史记录未改变。"
        }
    }

    private func closeWorkspace() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    private func dragBasisIsCurrent(_ hit: PlaneGeometryPointDragHit, view index: Int) -> Bool {
        guard session.current.revision.rawValue == hit.sourceRevision,
              session.current.content.views.indices.contains(index) else { return false }
        return session.current.content.views[index].viewConfigurationBasis == hit.viewConfigurationBasis
    }

    private func createConstruction() {
        do {
            let center = try pointDefinition(x: centerX, y: centerY,
                                             xErrorBound: centerXErrorBound, yErrorBound: centerYErrorBound)
            let through = try pointDefinition(x: throughX, y: throughY,
                                              xErrorBound: throughXErrorBound, yErrorBound: throughYErrorBound)
            let isApproximate = useApproximateCoordinates
            let circleID = try Self.commitConstruction(center: center, through: through, in: &session)
            selectCreatedConstruction(circleID)
            message = isApproximate
                ? "已新增近似坐标构造（\(approximateErrorBoundSummary)）；圆分类仍可能未知，仅按代表值预览。"
                : "已在同一文档 revision 新增 A、B、C，并为两个视图分配独立显示实例。"
        } catch {
            message = "几何候选未提交：\(error.localizedDescription)"
        }
    }

    private var diskPreview: PlaneWorkspaceRegion? {
        guard let halfPlaneCut, let selectedCircleID else { return nil }
        return Self.previewCut(halfPlaneCut, circleID: selectedCircleID, in: session)
    }

    private var diskPreviewStatus: String {
        guard let diskPreview else { return "交集预览暂不可用：圆缺少精确坐标，或超出精确计算范围。" }
        if diskPreview.isEmptyDiskIntersection { return "交集为空集 ∅。仅预览，不保存。" }
        return "开圆盘与半平面的交集 · 上色为交集，虚线不含边界 · 空输入回车清除"
    }

    static func previewCut(
        _ command: PlaneGeometryHalfPlaneCommand, circleID: EntityID,
        in session: PlaneGeometryDocumentArchiveSession
    ) -> PlaneWorkspaceRegion? {
        PlaneWorkspaceRegion.openGeometryDiskIntersection(
            circleID: circleID, geometry: session.current.content.geometry, cut: command.cut
        )
    }

    private func submitCircleCommand() {
        let input = circleCommandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            halfPlaneCut = nil
            return
        }
        if !input.hasPrefix("圆") && !input.lowercased().hasPrefix("circle")
            && (input.contains("x") || input.contains("y") || input.contains(where: { "<>≤≥".contains($0) })) {
            halfPlaneCut = nil
            guard #available(macOS 14.0, *) else {
                message = "交集预览需要 macOS 14 或更新版本。"
                return
            }
            guard selectedCircle != nil else {
                message = "请先选择一个圆构造。"
                return
            }
            guard let command = try? PlaneGeometryHalfPlaneCommand(circleCommandText) else {
                message = "请输入一个线性不等式，如 x<0、x+y≤1 或 2x-y>-1/2。"
                return
            }
            halfPlaneCut = command
            circleCommandText = ""
            message = nil
            return
        }
        do {
            let circleID = try Self.commitCircleCommand(circleCommandText, in: &session)
            selectCreatedConstruction(circleID)
            circleCommandText = ""
            message = "已新增圆 C。A 是圆心，B 是圆上点；可撤销。"
        } catch PlaneGeometryCoordinateInputError.invalidFormat {
            message = "未创建圆。请输入整数或分母非零的分数，如 圆((0,0),(3,4))。"
        } catch {
            message = "几何候选未提交：\(error.localizedDescription)"
        }
    }

    private func selectCreatedConstruction(_ circleID: EntityID) {
        selectedCircleID = circleID
        loadPointCoordinates()
        reconcilePointSelection()
        loadSelectedPointCoordinates()
    }

    @discardableResult
    static func commitCircleCommand(
        _ input: String, in session: inout PlaneGeometryDocumentArchiveSession
    ) throws -> EntityID {
        guard let command = try? PlaneGeometryCircleCommand(input) else {
            throw PlaneGeometryCoordinateInputError.invalidFormat
        }
        return try commitCircleCommand(command, in: &session)
    }

    @discardableResult
    static func commitCircleCommand(
        _ command: PlaneGeometryCircleCommand, in session: inout PlaneGeometryDocumentArchiveSession
    ) throws -> EntityID {
        try commitConstruction(center: command.center, through: command.through, in: &session)
    }

    private static func commitConstruction(
        center: GeometryPointDefinition, through: GeometryPointDefinition,
        in session: inout PlaneGeometryDocumentArchiveSession
    ) throws -> EntityID {
        let a = EntityID()
        let b = EntityID()
        let c = EntityID()
        let base = session.current
        let baseViews = base.content.views
        let first = try makeUpdatedView(baseViews[0], points: [a, b], circle: c)
        let second = try makeUpdatedView(baseViews[1], points: [a, b], circle: c)
        let request = PlaneCenterThroughCircleRequest(
            centerPointID: a, throughPointID: b, circleID: c, center: center, through: through
        )
        _ = try session.createCenterThroughCircle(
            request, firstView: first, secondView: second, basedOn: base.revision
        )
        return c
    }

    private func deleteThroughPoint() {
        guard let point = point(for: .through) else {
            message = "点 B 已不存在；可撤销以恢复原对象。"
            return
        }
        let oldViews = session.current.content.views
        do {
            func removingPointBinding(from view: PlaneGeometryCanvasViewRequest) throws -> PlaneGeometryCanvasViewRequest {
                let (nextRevision, overflow) = view.viewConfigurationBasis.revision.addingReportingOverflow(1)
                guard !overflow else {
                    throw PlaneGeometryDocumentError.viewRevisionOverflow(
                        view.viewConfigurationBasis.viewIdentity
                    )
                }
                var pointInstances = view.pointDisplayInstances
                pointInstances.removeValue(forKey: point.id)
                return PlaneGeometryCanvasViewRequest(
                    viewConfigurationBasis: CanvasViewConfigurationBasis(
                        viewIdentity: view.viewConfigurationBasis.viewIdentity,
                        revision: nextRevision
                    ),
                    viewport: view.viewport,
                    pointDisplayInstances: pointInstances,
                    circleDisplayInstances: view.circleDisplayInstances
                )
            }
            let first = try removingPointBinding(from: oldViews[0])
            let second = try removingPointBinding(from: oldViews[1])
            _ = try session.removePoint(
                point.id,
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            throughXErrorBound = ""
            throughYErrorBound = ""
            reconcilePointSelection()
            loadSelectedPointCoordinates()
            message = "已删除点 B；圆 C 保留原 Entity 引用并显示失联状态。可撤销恢复。"
        } catch {
            message = "删除点 B 未提交：\(error.localizedDescription)"
        }
    }

    private func deleteSelectedCircle() {
        guard let circle = selectedCircle else {
            message = "没有选中的圆，未执行删除。"
            return
        }
        let oldViews = session.current.content.views
        do {
            func removingCircleBinding(from view: PlaneGeometryCanvasViewRequest) throws -> PlaneGeometryCanvasViewRequest {
                let (nextRevision, overflow) = view.viewConfigurationBasis.revision.addingReportingOverflow(1)
                guard !overflow else {
                    throw PlaneGeometryDocumentError.viewRevisionOverflow(
                        view.viewConfigurationBasis.viewIdentity
                    )
                }
                var circleInstances = view.circleDisplayInstances
                circleInstances.removeValue(forKey: circle.id)
                return PlaneGeometryCanvasViewRequest(
                    viewConfigurationBasis: CanvasViewConfigurationBasis(
                        viewIdentity: view.viewConfigurationBasis.viewIdentity,
                        revision: nextRevision
                    ),
                    viewport: view.viewport,
                    pointDisplayInstances: view.pointDisplayInstances,
                    circleDisplayInstances: circleInstances
                )
            }
            let first = try removingCircleBinding(from: oldViews[0])
            let second = try removingCircleBinding(from: oldViews[1])
            _ = try session.removeCircle(
                circle.id,
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            reconcileSelection()
            if selectedCircle == nil {
                centerX = "0"
                centerY = "0"
                throughX = "3"
                throughY = "4"
                centerXErrorBound = ""
                centerYErrorBound = ""
                throughXErrorBound = ""
                throughYErrorBound = ""
                useApproximateCoordinates = false
            } else {
                loadPointCoordinates()
            }
            message = "已删除所选圆定义；点对象及其双视图展示身份保留。可撤销恢复。"
        } catch {
            message = "删除所选圆未提交：\(error.localizedDescription)"
        }
    }

    private func deleteSelectedCircleConstruction() {
        guard let circle = selectedCircle else {
            message = "没有选中的圆构造，未执行删除。"
            return
        }
        let oldViews = session.current.content.views
        let removedPointIDs = unsharedPointIDs(for: circle)
        do {
            func removingConstructionBindings(from view: PlaneGeometryCanvasViewRequest) throws -> PlaneGeometryCanvasViewRequest {
                let (nextRevision, overflow) = view.viewConfigurationBasis.revision.addingReportingOverflow(1)
                guard !overflow else {
                    throw PlaneGeometryDocumentError.viewRevisionOverflow(view.viewConfigurationBasis.viewIdentity)
                }
                var pointInstances = view.pointDisplayInstances
                removedPointIDs.forEach { pointInstances.removeValue(forKey: $0) }
                var circleInstances = view.circleDisplayInstances
                circleInstances.removeValue(forKey: circle.id)
                return PlaneGeometryCanvasViewRequest(
                    viewConfigurationBasis: CanvasViewConfigurationBasis(
                        viewIdentity: view.viewConfigurationBasis.viewIdentity,
                        revision: nextRevision
                    ),
                    viewport: view.viewport,
                    pointDisplayInstances: pointInstances,
                    circleDisplayInstances: circleInstances
                )
            }
            let first = try removingConstructionBindings(from: oldViews[0])
            let second = try removingConstructionBindings(from: oldViews[1])
            _ = try session.removeCircleAndUnsharedPoints(
                circle.id,
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            reconcileSelection()
            loadPointCoordinates()
            reconcilePointSelection()
            loadSelectedPointCoordinates()
            message = removedPointIDs.isEmpty
                ? "已删除所选圆；其 A/B 点被其他圆共享，因此保留。可撤销恢复。"
                : "已删除所选圆及未被其他圆引用的点；共享点保留。可撤销恢复。"
        } catch {
            message = "删除圆构造未提交：\(error.localizedDescription)"
        }
    }

    private func unsharedPointIDs(for circle: GeometryCircle<EntityID>) -> Set<EntityID> {
        let geometry = session.current.content.geometry
        let remainingReferences = geometry.circles
            .filter { $0.id != circle.id }
            .reduce(into: Set<EntityID>()) { references, remaining in
                references.insert(remaining.definition.center.key)
                references.insert(remaining.definition.through.key)
            }
        let existingPointIDs = Set(geometry.points.map(\.id))
        return Set([circle.definition.center.key, circle.definition.through.key])
            .intersection(existingPointIDs)
            .subtracting(remainingReferences)
    }

    private func toggleCircleDisplay(_ circleID: EntityID, view index: Int) {
        let oldViews = session.current.content.views
        guard oldViews.indices.contains(index) else { return }
        let oldView = oldViews[index]
        let (nextRevision, overflow) = oldView.viewConfigurationBasis.revision.addingReportingOverflow(1)
        guard !overflow else {
            message = "视图版本已耗尽，未修改圆 C 的显示实例。"
            return
        }
        var circleInstances = oldView.circleDisplayInstances
        if circleInstances.removeValue(forKey: circleID) == nil {
            circleInstances[circleID] = UUID()
        }
        let updatedView = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(
                viewIdentity: oldView.viewConfigurationBasis.viewIdentity,
                revision: nextRevision
            ),
            viewport: oldView.viewport,
            pointDisplayInstances: oldView.pointDisplayInstances,
            circleDisplayInstances: circleInstances
        )
        let first = index == 0 ? updatedView : oldViews[0]
        let second = index == 1 ? updatedView : oldViews[1]
        do {
            _ = try session.updateViews(
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            message = circleInstances[circleID] == nil
                ? "已移除圆 C 在\(index == 0 ? "视图 1" : "视图 2")中的显示实例；几何对象仍保留。"
                : "已为\(index == 0 ? "视图 1" : "视图 2")创建新的 C 显示实例；几何对象身份不变。"
        } catch {
            message = "圆 C 的视图显示更新未提交：\(error.localizedDescription)"
        }
    }

    private func pointDefinition(
        x: String,
        y: String,
        xErrorBound: String,
        yErrorBound: String
    ) throws -> GeometryPointDefinition {
        if useApproximateCoordinates {
            return .approximate(ApproximateFreePointDefinition(
                x: try parseApproximateCoordinate(x, errorBound: xErrorBound),
                y: try parseApproximateCoordinate(y, errorBound: yErrorBound)))
        }
        return .exact(FreePointDefinition(x: try parseExactCoordinate(x), y: try parseExactCoordinate(y)))
    }

    private static func makeUpdatedView(
        _ old: PlaneGeometryCanvasViewRequest,
        points: [EntityID],
        circle: EntityID
    ) throws -> PlaneGeometryCanvasViewRequest {
        let (revision, overflow) = old.viewConfigurationBasis.revision.addingReportingOverflow(1)
        guard !overflow else {
            throw PlaneGeometryDocumentError.viewRevisionOverflow(old.viewConfigurationBasis.viewIdentity)
        }
        var pointInstances = old.pointDisplayInstances
        for point in points { pointInstances[point] = UUID() }
        var circleInstances = old.circleDisplayInstances
        circleInstances[circle] = UUID()
        return PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(
                viewIdentity: old.viewConfigurationBasis.viewIdentity,
                revision: revision
            ),
            viewport: old.viewport,
            pointDisplayInstances: pointInstances,
            circleDisplayInstances: circleInstances
        )
    }

    private func zoom(view index: Int, scale: Double) {
        let views = session.current.content.views
        guard views.indices.contains(index) else { return }
        let old = views[index]
        do {
            let configuration = PlaneViewportConfiguration(
                viewIdentity: PlaneViewIdentity(rawValue: old.viewConfigurationBasis.viewIdentity),
                revision: old.viewConfigurationBasis.revision,
                viewport: old.viewport
            )
            let center = CanvasPoint(x: old.viewport.size.width / 2, y: old.viewport.size.height / 2)
            let changed = try configuration.zoomed(by: scale, aroundScreenPoint: center)
            commitView(changed, at: index)
        } catch {
            message = "视图缩放未提交：\(error.localizedDescription)"
        }
    }

    private func pan(view index: Int, delta: CanvasPoint) {
        let views = session.current.content.views
        guard views.indices.contains(index) else { return }
        let old = views[index]
        do {
            let configuration = PlaneViewportConfiguration(
                viewIdentity: PlaneViewIdentity(rawValue: old.viewConfigurationBasis.viewIdentity),
                revision: old.viewConfigurationBasis.revision,
                viewport: old.viewport
            )
            commitView(try configuration.panned(byScreenDelta: delta), at: index)
        } catch {
            message = "视图平移未提交：\(error.localizedDescription)"
        }
    }

    private func reset(view index: Int) {
        let views = session.current.content.views
        guard views.indices.contains(index) else { return }
        let old = views[index]
        let defaultViewport = Self.viewport()
        let (nextRevision, overflow) = old.viewConfigurationBasis.revision.addingReportingOverflow(1)
        guard !overflow else {
            message = "视图版本已达到上限，无法重置。"
            return
        }
        let changed = PlaneViewportConfiguration(
            viewIdentity: PlaneViewIdentity(rawValue: old.viewConfigurationBasis.viewIdentity),
            revision: nextRevision,
            viewport: defaultViewport
        )
        commitView(changed, at: index)
    }

    private func commitView(_ configuration: PlaneViewportConfiguration, at index: Int) {
        let currentViews = session.current.content.views
        guard currentViews.indices.contains(index) else { return }
        let old = currentViews[index]
        let changedView = PlaneGeometryCanvasViewRequest(
            viewConfigurationBasis: CanvasViewConfigurationBasis(
                viewIdentity: configuration.basis.viewIdentity.rawValue,
                revision: configuration.basis.revision
            ),
            viewport: configuration.viewport,
            pointDisplayInstances: old.pointDisplayInstances,
            circleDisplayInstances: old.circleDisplayInstances
        )
        var first = currentViews[0]
        var second = currentViews[1]
        if index == 0 { first = changedView } else { second = changedView }
        do {
            _ = try session.updateViews(
                firstView: first,
                secondView: second,
                basedOn: session.current.revision
            )
            message = "\(index == 0 ? "视图 1" : "视图 2")相机已独立更新并写入文档历史。"
        } catch {
            message = "视图配置未提交：\(error.localizedDescription)"
        }
    }

    private func undo() {
        do {
            _ = try session.undo(basedOn: session.current.revision)
            reconcileSelection()
            loadPointCoordinates()
            reconcilePointSelection()
            loadSelectedPointCoordinates()
            message = "已撤销最近一次几何文档事务。"
        } catch {
            message = "无法撤销几何操作：\(error.localizedDescription)"
        }
    }

    private func redo() {
        do {
            _ = try session.redo(basedOn: session.current.revision)
            reconcileSelection()
            loadPointCoordinates()
            reconcilePointSelection()
            loadSelectedPointCoordinates()
            message = "已重做最近一次几何或视图事务。"
        } catch {
            message = "无法重做几何操作：\(error.localizedDescription)"
        }
    }
}

private struct PlaneGeometryPointDragPreview {
    let hit: PlaneGeometryPointDragHit
    let originalDefinition: GeometryPointDefinition
    let definition: ApproximateFreePointDefinition

    func replacingDefinition(_ definition: ApproximateFreePointDefinition) -> Self {
        Self(hit: hit, originalDefinition: originalDefinition, definition: definition)
    }
}

private struct PlaneGeometryCanvasSurface: View {
    let presentation: CanvasGeometryPresentation?
    let region: PlaneWorkspaceRegion?
    let regionCircleDisplayID: UUID?
    let viewport: CanvasCartesianViewport
    var previewOffset: CGSize = .zero
    var previewScale: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            guard let presentation,
                  let projected = try? CanvasGeometryProjector.project(presentation) else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: previewScale, y: previewScale)
            context.translateBy(x: -center.x + previewOffset.width / previewScale,
                                y: -center.y + previewOffset.height / previewScale)
            if #available(macOS 14.0, *), let region {
                PlaneWorkspaceRegionOverlay.draw(
                    region, tint: .teal, context: context, size: size,
                    x: viewport.xRange.lowerBound...viewport.xRange.upperBound,
                    y: viewport.yRange.lowerBound...viewport.yRange.upperBound
                )
            }
            var axes = Path()
            axes.move(to: CGPoint(x: center.x, y: 0))
            axes.addLine(to: CGPoint(x: center.x, y: size.height))
            axes.move(to: CGPoint(x: 0, y: center.y))
            axes.addLine(to: CGPoint(x: size.width, y: center.y))
            context.stroke(axes, with: .color(.gray.opacity(0.3)), lineWidth: 1)

            for item in projected.items {
                // Avoid drawing a solid construction circle over the open disk guide.
                if #available(macOS 14.0, *), region != nil,
                   item.displayInstanceIdentifier == regionCircleDisplayID { continue }
                switch item.shape {
                case .point(let p, _), .pointMarker(let p, _):
                    let rect = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: rect), with: .color(.blue))
                case let .circle(c, rx, ry, _, _):
                    let rect = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(.blue), lineWidth: 1.5)
                case .unavailable:
                    continue
                }
            }
        }
        .accessibilityLabel("Geometry canvas")
    }
}
#endif
