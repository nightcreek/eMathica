import AppKit
import CanvasCore
import SceneKit
import simd
import SwiftUI

final class SpaceCameraNode: SCNNode {
    var fittedDistance: CGFloat?
}

enum SpaceCameraAction: Equatable {
    case orbitLeft
    case orbitRight
    case orbitUp
    case orbitDown
    case zoomIn
    case zoomOut
    case panLeft
    case panRight
    case panUp
    case panDown
    case frameSpatialPoints
}

struct SpaceCameraCommand: Equatable {
    let identity: UUID
    let action: SpaceCameraAction
}

struct SpaceCameraConfigurationEchoGate {
    private(set) var lastObserved: CanvasCameraConfiguration3D?
    private(set) var pendingLocalConfiguration: CanvasCameraConfiguration3D?

    mutating func shouldSuppress(_ incoming: CanvasCameraConfiguration3D?) -> Bool {
        guard let pendingLocalConfiguration else {
            lastObserved = incoming
            return false
        }
        if incoming == pendingLocalConfiguration {
            self.pendingLocalConfiguration = nil
            lastObserved = incoming
            return false
        }
        guard incoming == lastObserved else {
            self.pendingLocalConfiguration = nil
            lastObserved = incoming
            return false
        }
        return true
    }

    mutating func recordLocal(_ configuration: CanvasCameraConfiguration3D) {
        pendingLocalConfiguration = configuration == lastObserved ? nil : configuration
    }
}

final class SpaceControlledSceneView: SCNView {
    weak var cameraNode: SCNNode?
    weak var cameraTarget: SCNNode?
    var onCameraConfigurationChange: ((CanvasCameraConfiguration3D) -> Void)?
    var onViewportSamplingDomainChange: ((SpaceViewportSamplingDomain?, ContinuousClock.Instant) -> Void)?
    private(set) var viewportSamplingDomain: SpaceViewportSamplingDomain?
    private(set) var viewportSamplingDomainFailure: SpaceViewportSamplingDomain.Failure?
    var samplingDomainSceneAxisScale = SIMD3<Double>(repeating: 1)
    var samplingDepthPolicy = SpaceViewportSamplingDomain.DepthPolicy(nearScale: 0.25, farScale: 1.5)
    var samplingComputeMarginPixels = 40.0
    var spatialPointMoveModeEnabled = false
    var onSpatialPointDrag: ((SpaceControlledSceneView, SpaceSpatialPointDragPhase, NSPoint) -> Bool)?
    var onPlotBoxMathPan: ((SIMD2<Double>) -> Void)?
    var onPlotBoxMathZoom: ((Double) -> Void)?
    func applyCalculatorBackground(_ color: NSColor) {
        if backgroundColor != color { backgroundColor = color }
        sceneOverview?.applyCalculatorBackground(color)
    }

    var sceneOverview: SpaceSceneOverviewInsetView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let sceneOverview {
                sceneOverview.applyCalculatorBackground(backgroundColor)
                addSubview(sceneOverview)
            }
            needsLayout = true
        }
    }
    private var pendingScrollCommit: Task<Void, Never>?
    private var isDraggingSpatialPoint = false
    private var ignoresRightMouseGesture = false

    func connect(cameraNode: SCNNode, target: SCNNode) {
        self.cameraNode = cameraNode
        cameraTarget = target
        pointOfView = cameraNode
        defaultCameraController.minimumVerticalAngle = -SpaceSceneCameraController.orbitElevationLimitDegrees
        defaultCameraController.maximumVerticalAngle = SpaceSceneCameraController.orbitElevationLimitDegrees
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateViewportSamplingDomain()
    }

    override func setBoundsSize(_ newSize: NSSize) {
        super.setBoundsSize(newSize)
        updateViewportSamplingDomain()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateViewportSamplingDomain()
    }

    override func layout() {
        super.layout()
        updateViewportSamplingDomain()
        guard let sceneOverview else { return }
        sceneOverview.setFrameOrigin(NSPoint(
            x: 12,
            y: bounds.height - sceneOverview.frame.height - 12
        ))
        sceneOverview.isHidden = !sceneOverview.isAvailableToShow
            || bounds.width < 620
            || bounds.height < 380
    }

    override func mouseUp(with event: NSEvent) {
        if spatialPointMoveModeEnabled {
            if isDraggingSpatialPoint {
                _ = onSpatialPointDrag?(self, .ended, convert(event.locationInWindow, from: nil))
            }
            isDraggingSpatialPoint = false
            return
        }
        super.mouseUp(with: event)
        publishCameraConfiguration()
        updateViewportSamplingDomain()
    }

    override func mouseDown(with event: NSEvent) {
        guard spatialPointMoveModeEnabled else {
            super.mouseDown(with: event)
            return
        }
        isDraggingSpatialPoint = onSpatialPointDrag?(
            self, .began, convert(event.locationInWindow, from: nil)
        ) ?? false
    }

    override func mouseDragged(with event: NSEvent) {
        if spatialPointMoveModeEnabled {
            if isDraggingSpatialPoint {
                _ = onSpatialPointDrag?(
                    self, .changed, convert(event.locationInWindow, from: nil)
                )
            }
            return
        }
        if event.modifierFlags.contains(.option), let onPlotBoxMathPan {
            onPlotBoxMathPan(SIMD2(Double(event.deltaX), Double(event.deltaY)))
            return
        }
        super.mouseDragged(with: event)
        updateViewportSamplingDomain()
    }

    override func rightMouseUp(with event: NSEvent) {
        if ignoresRightMouseGesture {
            ignoresRightMouseGesture = false
            return
        }
        super.rightMouseUp(with: event)
        if !isDraggingSpatialPoint {
            publishCameraConfiguration()
            updateViewportSamplingDomain()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard !isDraggingSpatialPoint else {
            ignoresRightMouseGesture = true
            return
        }
        ignoresRightMouseGesture = false
        super.rightMouseDown(with: event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard !isDraggingSpatialPoint, !ignoresRightMouseGesture else { return }
        super.rightMouseDragged(with: event)
        updateViewportSamplingDomain()
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isDraggingSpatialPoint else { return }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY * 10
        guard delta.isFinite, delta != 0 else { return }
        let exponent = min(max(-Double(delta) * 0.01, -2), 2)
        // Normal scroll zooms the mathematical coordinate axes inside the Plot Box;
        // Option+scroll adjusts camera distance if needed.
        if !event.modifierFlags.contains(.option), let onPlotBoxMathZoom {
            onPlotBoxMathZoom(exp(exponent))
            return
        }
        guard let cameraNode, let cameraTarget else { return }
        SpaceSceneCameraController.zoom(
            by: CGFloat(exp(exponent)),
            cameraNode: cameraNode,
            target: cameraTarget
        )
        updateViewportSamplingDomain()
        scheduleScrollCommit()
    }

    override func magnify(with event: NSEvent) {
        if !event.modifierFlags.contains(.option), let onPlotBoxMathZoom {
            let factor = 1.0 / max(0.25, 1.0 + Double(event.magnification))
            onPlotBoxMathZoom(factor)
            return
        }
        super.magnify(with: event)
    }

    private func scheduleScrollCommit() {
        pendingScrollCommit?.cancel()
        pendingScrollCommit = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            guard let self else { return }
            self.pendingScrollCommit = nil
            self.publishCameraConfiguration()
        }
    }

    private func publishCameraConfiguration() {
        pendingScrollCommit?.cancel()
        pendingScrollCommit = nil
        guard let cameraNode, let cameraTarget,
              let configuration = SpaceSceneCameraController.configuration(
                cameraNode: cameraNode, target: cameraTarget
              ) else { return }
        Task { @MainActor [weak self] in
            self?.onCameraConfigurationChange?(configuration)
        }
    }

    private func updateViewportSamplingDomain() {
        let nextDomain: SpaceViewportSamplingDomain?
        let nextFailure: SpaceViewportSamplingDomain.Failure?
        guard let cameraNode, let cameraTarget, let camera = cameraNode.camera else {
            nextDomain = nil
            nextFailure = .invalidCamera
            publishViewportDomainIfChanged(nextDomain, failure: nextFailure)
            return
        }
        let cameraPosition = cameraNode.worldPosition
        let targetPosition = cameraTarget.worldPosition
        let backingBounds = convertToBacking(bounds)
        let fov = Double(camera.fieldOfView) * .pi / 180
        do {
            nextDomain = try SpaceViewportSamplingDomain.make(
                cameraPosition: SIMD3(Double(cameraPosition.x), Double(cameraPosition.y), Double(cameraPosition.z)),
                target: SIMD3(Double(targetPosition.x), Double(targetPosition.y), Double(targetPosition.z)),
                upDirection: SIMD3(0, 1, 0),
                projection: .perspective(verticalFieldOfViewRadians: fov),
                viewportPixels: SIMD2(Double(backingBounds.width), Double(backingBounds.height)),
                targetSideFraction: 0.8,
                computeMarginPixels: samplingComputeMarginPixels,
                sceneAxisScale: samplingDomainSceneAxisScale,
                depthPolicy: samplingDepthPolicy
            )
            nextFailure = nil
        } catch let failure as SpaceViewportSamplingDomain.Failure {
            nextDomain = nil
            nextFailure = failure
        } catch {
            nextDomain = nil
            nextFailure = .unrepresentableDomain
        }
        publishViewportDomainIfChanged(nextDomain, failure: nextFailure)
    }

    private func publishViewportDomainIfChanged(
        _ nextDomain: SpaceViewportSamplingDomain?, failure: SpaceViewportSamplingDomain.Failure?
    ) {
        guard nextDomain != viewportSamplingDomain || failure != viewportSamplingDomainFailure else { return }
        viewportSamplingDomain = nextDomain
        viewportSamplingDomainFailure = failure
        let cameraEventInstant = ContinuousClock.now
        Task { @MainActor [weak self] in
            self?.onViewportSamplingDomainChange?(nextDomain, cameraEventInstant)
        }
    }

    func refreshViewportSamplingDomain() {
        updateViewportSamplingDomain()
    }
}

enum SpaceSpatialPointDragPhase {
    case began
    case changed
    case ended
}

struct SpaceCameraControls: View {
    let perform: (SpaceCameraAction) -> Void
    let canFrameSpatialPoints: Bool
    let accessibilityContext: String?

    init(
        canFrameSpatialPoints: Bool = false,
        accessibilityContext: String? = nil,
        perform: @escaping (SpaceCameraAction) -> Void
    ) {
        self.perform = perform
        self.canFrameSpatialPoints = canFrameSpatialPoints
        self.accessibilityContext = accessibilityContext
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                control("chevron.left", label: "Orbit camera left", action: .orbitLeft)
                control("chevron.up", label: "Orbit camera up", action: .orbitUp)
                control("chevron.down", label: "Orbit camera down", action: .orbitDown)
                control("chevron.right", label: "Orbit camera right", action: .orbitRight)
                Divider().frame(height: 16)
                control("minus.magnifyingglass", label: "Zoom out", action: .zoomOut)
                control("plus.magnifyingglass", label: "Zoom in", action: .zoomIn)
            }
            Divider().frame(width: 150)
            HStack(spacing: 4) {
                control("arrow.left", label: "Pan view left", action: .panLeft)
                control("arrow.up", label: "Pan view up", action: .panUp)
                control("arrow.down", label: "Pan view down", action: .panDown)
                control("arrow.right", label: "Pan view right", action: .panRight)
            }
            Button { perform(.frameSpatialPoints) } label: {
                Label("Frame 3D Points", systemImage: "scope")
            }
            .disabled(!canFrameSpatialPoints)
            .accessibilityLabel(accessibleLabel("Frame shared 3D points"))
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
        .padding(3)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func control(_ symbol: String, label: String, action: SpaceCameraAction) -> some View {
        Button { perform(action) } label: {
            Image(systemName: symbol).frame(width: 18, height: 16)
        }
        .accessibilityLabel(accessibleLabel(label))
        .help(accessibleLabel(label))
    }

    private func accessibleLabel(_ label: String) -> String {
        guard let accessibilityContext else { return label }
        return "\(accessibilityContext), \(label)"
    }
}

@MainActor
enum SpaceSceneCameraController {
    static let minimumDistance: CGFloat = 2
    static let maximumDistance: CGFloat = 1_000
    static let orbitElevationLimitDegrees: Float = 85
    static let maximumOrbitElevation = Double.pi / 2 - 5 * Double.pi / 180

    /// Captures the current SceneKit pose using Canvas's renderer-independent camera contract.
    static func configuration(cameraNode: SCNNode, target: SCNNode) -> CanvasCameraConfiguration3D? {
        guard let camera = cameraNode.camera else { return nil }
        return try? CanvasCameraConfiguration3D(
            position: CanvasPoint3D(
                x: Double(cameraNode.position.x), y: Double(cameraNode.position.y), z: Double(cameraNode.position.z)
            ),
            target: CanvasPoint3D(
                x: Double(target.position.x), y: Double(target.position.y), z: Double(target.position.z)
            ),
            upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
            verticalFieldOfViewDegrees: Double(camera.fieldOfView)
        )
    }

    /// A saved pose may predate Space's bounded orbit interaction. Keep the stored Canvas value intact,
    /// while mapping it to the nearest pose supported by this SceneKit camera adapter.
    static func supportedOrbitConfiguration(
        _ configuration: CanvasCameraConfiguration3D
    ) -> CanvasCameraConfiguration3D? {
        guard configuration.upDirection == CanvasVector3D(x: 0, y: 1, z: 0) else { return nil }
        let x = configuration.position.x - configuration.target.x
        let y = configuration.position.y - configuration.target.y
        let z = configuration.position.z - configuration.target.z
        let horizontalRadius = hypot(x, z)
        let distance = hypot(horizontalRadius, y)
        guard distance.isFinite, distance > 0 else { return nil }
        let elevation = atan2(y, horizontalRadius)
        let boundedElevation = min(max(elevation, -maximumOrbitElevation), maximumOrbitElevation)
        guard boundedElevation != elevation else { return configuration }

        let horizontalDirectionX: Double
        let horizontalDirectionZ: Double
        if horizontalRadius > 0 {
            horizontalDirectionX = x / horizontalRadius
            horizontalDirectionZ = z / horizontalRadius
        } else {
            horizontalDirectionX = 1
            horizontalDirectionZ = 0
        }
        let boundedHorizontalRadius = distance * cos(boundedElevation)
        return try? CanvasCameraConfiguration3D(
            position: CanvasPoint3D(
                x: configuration.target.x + horizontalDirectionX * boundedHorizontalRadius,
                y: configuration.target.y + distance * sin(boundedElevation),
                z: configuration.target.z + horizontalDirectionZ * boundedHorizontalRadius
            ),
            target: configuration.target,
            upDirection: configuration.upDirection,
            verticalFieldOfViewDegrees: configuration.verticalFieldOfViewDegrees
        )
    }

    static func matches(
        _ configuration: CanvasCameraConfiguration3D,
        cameraNode: SCNNode,
        target: SCNNode
    ) -> Bool {
        guard let supportedConfiguration = supportedOrbitConfiguration(configuration),
              let currentConfiguration = self.configuration(cameraNode: cameraNode, target: target) else {
            return false
        }
        return Float(currentConfiguration.position.x) == Float(supportedConfiguration.position.x)
            && Float(currentConfiguration.position.y) == Float(supportedConfiguration.position.y)
            && Float(currentConfiguration.position.z) == Float(supportedConfiguration.position.z)
            && Float(currentConfiguration.target.x) == Float(supportedConfiguration.target.x)
            && Float(currentConfiguration.target.y) == Float(supportedConfiguration.target.y)
            && Float(currentConfiguration.target.z) == Float(supportedConfiguration.target.z)
            && Float(currentConfiguration.verticalFieldOfViewDegrees)
                == Float(supportedConfiguration.verticalFieldOfViewDegrees)
    }

    /// Applies the subset of Canvas camera configurations supported by Space's current world-up SceneKit rig.
    @discardableResult
    static func apply(_ configuration: CanvasCameraConfiguration3D, cameraNode: SCNNode, target: SCNNode) -> Bool {
        guard let configuration = supportedOrbitConfiguration(configuration),
              let camera = cameraNode.camera else { return false }
        let position = SCNVector3(
            Float(configuration.position.x), Float(configuration.position.y), Float(configuration.position.z)
        )
        let targetPosition = SCNVector3(
            Float(configuration.target.x), Float(configuration.target.y), Float(configuration.target.z)
        )
        guard [position.x, position.y, position.z, targetPosition.x, targetPosition.y, targetPosition.z]
            .allSatisfy(\.isFinite),
              (try? CanvasCameraConfiguration3D(
                position: CanvasPoint3D(x: Double(position.x), y: Double(position.y), z: Double(position.z)),
                target: CanvasPoint3D(
                    x: Double(targetPosition.x), y: Double(targetPosition.y), z: Double(targetPosition.z)
                ),
                upDirection: configuration.upDirection,
                verticalFieldOfViewDegrees: configuration.verticalFieldOfViewDegrees
              )) != nil else { return false }
        target.position = targetPosition
        cameraNode.position = position
        camera.projectionDirection = .vertical
        camera.fieldOfView = CGFloat(configuration.verticalFieldOfViewDegrees)
        recordFittedDistance(cameraNode: cameraNode, target: target)
        return true
    }

    static func recordFittedDistance(cameraNode: SCNNode, target: SCNNode) {
        let offset = SCNVector3(
            cameraNode.position.x - target.position.x,
            cameraNode.position.y - target.position.y,
            cameraNode.position.z - target.position.z
        )
        let distance = sqrt(offset.x * offset.x + offset.y * offset.y + offset.z * offset.z)
        guard distance.isFinite, distance > 0 else { return }
        (cameraNode as? SpaceCameraNode)?.fittedDistance = distance
        updateClipPlanes(cameraNode: cameraNode, target: target)
    }

    static func configureClipPlanes(camera: SCNCamera, distance: Double) {
        guard distance.isFinite, distance > 0 else { return }
        camera.zNear = CGFloat(max(0.01, distance / 10_000))
        camera.zFar = CGFloat(max(10_000, distance * 4))
    }

    static func clampDistance(cameraNode: SCNNode, target: SCNNode) {
        let offset = SCNVector3(
            cameraNode.position.x - target.position.x,
            cameraNode.position.y - target.position.y,
            cameraNode.position.z - target.position.z
        )
        let distance = sqrt(offset.x * offset.x + offset.y * offset.y + offset.z * offset.z)
        guard distance.isFinite, distance > 0 else { return }
        let bounds = distanceBounds(cameraNode: cameraNode)
        let boundedDistance = min(max(distance, bounds.lowerBound), bounds.upperBound)
        guard boundedDistance != distance else { return }
        let factor = boundedDistance / distance
        cameraNode.position = SCNVector3(
            target.position.x + offset.x * factor,
            target.position.y + offset.y * factor,
            target.position.z + offset.z * factor
        )
        updateClipPlanes(cameraNode: cameraNode, target: target)
    }

    /// Fits the current view to displayed Geometry points without rescaling their coordinates.
    @discardableResult
    static func frame(points: [SCNVector3], cameraNode: SCNNode, target: SCNNode) -> Bool {
        guard !points.isEmpty, let camera = cameraNode.camera else { return false }
        let coordinates = points.map { SIMD3(Double($0.x), Double($0.y), Double($0.z)) }
        guard coordinates.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return false }
        var minimum = coordinates[0]
        var maximum = coordinates[0]
        for point in coordinates.dropFirst() {
            minimum = simd_min(minimum, point)
            maximum = simd_max(maximum, point)
        }
        let center = (minimum + maximum) / 2
        let halfDiagonal = length(maximum - minimum) / 2
        let coordinateExtent = max(
            abs(minimum.x), abs(minimum.y), abs(minimum.z),
            abs(maximum.x), abs(maximum.y), abs(maximum.z)
        )
        let markerRadius = max(coordinateExtent * 0.025, 0.035)
        let fieldOfView = Double(camera.fieldOfView) * .pi / 180
        guard fieldOfView.isFinite, fieldOfView > 0, fieldOfView < .pi else { return false }
        let fitRadius = max(halfDiagonal, markerRadius)
        let distance = max(fitRadius / sin(fieldOfView / 2) * 1.5, 5)
        let directionLength = sqrt(2 + pow(0.72, 2))
        let position = CanvasPoint3D(
            x: center.x + distance / directionLength,
            y: center.y + distance * 0.72 / directionLength,
            z: center.z + distance / directionLength
        )
        guard let configuration = try? CanvasCameraConfiguration3D(
            position: position,
            target: CanvasPoint3D(x: center.x, y: center.y, z: center.z),
            upDirection: CanvasVector3D(x: 0, y: 1, z: 0),
            verticalFieldOfViewDegrees: Double(camera.fieldOfView)
        ) else { return false }
        return apply(configuration, cameraNode: cameraNode, target: target)
    }

    static func updateClipPlanes(cameraNode: SCNNode, target: SCNNode) {
        guard let camera = cameraNode.camera else { return }
        let offset = SCNVector3(
            cameraNode.position.x - target.position.x,
            cameraNode.position.y - target.position.y,
            cameraNode.position.z - target.position.z
        )
        let distance = sqrt(offset.x * offset.x + offset.y * offset.y + offset.z * offset.z)
        configureClipPlanes(camera: camera, distance: Double(distance))
    }

    static func panOffset(action: SpaceCameraAction, right: SCNVector3, up: SCNVector3, amount: CGFloat) -> SCNVector3? {
        let direction: SCNVector3
        switch action {
        case .panLeft: direction = SCNVector3(-right.x, -right.y, -right.z)
        case .panRight: direction = right
        case .panUp: direction = up
        case .panDown: direction = SCNVector3(-up.x, -up.y, -up.z)
        default: return nil
        }
        let length = sqrt(direction.x * direction.x + direction.y * direction.y + direction.z * direction.z)
        guard length.isFinite, length > 0, amount.isFinite else { return nil }
        return SCNVector3(
            direction.x / length * amount,
            direction.y / length * amount,
            direction.z / length * amount
        )
    }

    private static func distanceBounds(cameraNode: SCNNode) -> ClosedRange<CGFloat> {
        guard let fittedDistance = (cameraNode as? SpaceCameraNode)?.fittedDistance else {
            return minimumDistance...maximumDistance
        }
        return max(minimumDistance, fittedDistance / 1_000)...max(maximumDistance, fittedDistance * 4)
    }

    static func apply(_ action: SpaceCameraAction, cameraNode: SCNNode, target: SCNNode) {
        let offset = SCNVector3(
            cameraNode.position.x - target.position.x,
            cameraNode.position.y - target.position.y,
            cameraNode.position.z - target.position.z
        )
        let distance: CGFloat = max(sqrt(offset.x * offset.x + offset.y * offset.y + offset.z * offset.z), 0.001)
        switch action {
        case .orbitLeft, .orbitRight, .orbitUp, .orbitDown:
            let horizontalAngle: Double = action == .orbitLeft ? -.pi / 12 : action == .orbitRight ? .pi / 12 : 0
            let verticalAngle: Double = action == .orbitUp ? -.pi / 12 : action == .orbitDown ? .pi / 12 : 0
            let x = Double(offset.x)
            let y = Double(offset.y)
            let z = Double(offset.z)
            let orbitDistance = Double(distance)
            let horizontalX = x * cos(horizontalAngle) + z * sin(horizontalAngle)
            let horizontalZ = -x * sin(horizontalAngle) + z * cos(horizontalAngle)
            let horizontalRadius = hypot(horizontalX, horizontalZ)
            let elevation = atan2(y, horizontalRadius)
            let boundedElevation = min(
                max(elevation - verticalAngle, -maximumOrbitElevation), maximumOrbitElevation
            )
            let boundedHorizontalRadius = orbitDistance * cos(boundedElevation)
            let horizontalDirectionX: Double
            let horizontalDirectionZ: Double
            if horizontalRadius > 0 {
                horizontalDirectionX = horizontalX / horizontalRadius
                horizontalDirectionZ = horizontalZ / horizontalRadius
            } else {
                // A camera exactly on the pole has no defined azimuth. Pick a stable meridian
                // before moving it back into the supported orbit range.
                horizontalDirectionX = 1
                horizontalDirectionZ = 0
            }
            cameraNode.position = SCNVector3(
                target.position.x + CGFloat(horizontalDirectionX * boundedHorizontalRadius),
                target.position.y + CGFloat(orbitDistance * sin(boundedElevation)),
                target.position.z + CGFloat(horizontalDirectionZ * boundedHorizontalRadius)
            )
        case .zoomIn, .zoomOut:
            let scale: CGFloat = action == .zoomIn ? 0.82 : 1.22
            zoom(by: scale, cameraNode: cameraNode, target: target)
        case .panLeft, .panRight, .panUp, .panDown:
            let amount = distance * 0.08
            guard let coordinateSpace = target.parent else { return }
            let camera = cameraNode.presentation
            let right = camera.convertVector(SCNVector3(1, 0, 0), to: coordinateSpace)
            let up = camera.convertVector(SCNVector3(0, 1, 0), to: coordinateSpace)
            guard let delta = panOffset(
                action: action,
                right: right,
                up: up,
                amount: amount
            ) else { return }
            target.position.x += delta.x
            target.position.y += delta.y
            target.position.z += delta.z
            cameraNode.position.x += delta.x
            cameraNode.position.y += delta.y
            cameraNode.position.z += delta.z
        case .frameSpatialPoints:
            break
        }
        updateClipPlanes(cameraNode: cameraNode, target: target)
    }

    static func zoom(by scale: CGFloat, cameraNode: SCNNode, target: SCNNode) {
        guard scale.isFinite, scale > 0 else { return }
        let offset = SCNVector3(
            cameraNode.position.x - target.position.x,
            cameraNode.position.y - target.position.y,
            cameraNode.position.z - target.position.z
        )
        let distance = sqrt(offset.x * offset.x + offset.y * offset.y + offset.z * offset.z)
        guard distance.isFinite, distance > 0 else { return }
        let bounds = distanceBounds(cameraNode: cameraNode)
        let nextDistance = min(max(distance * scale, bounds.lowerBound), bounds.upperBound)
        let scaleFactor = nextDistance / distance
        cameraNode.position = SCNVector3(
            target.position.x + offset.x * scaleFactor,
            target.position.y + offset.y * scaleFactor,
            target.position.z + offset.z * scaleFactor
        )
        updateClipPlanes(cameraNode: cameraNode, target: target)
    }
}
