import SceneKit

@MainActor
final class SpaceSceneOverviewController {
    let cameraNode: SpaceCameraNode
    let cameraTarget = SCNNode()
    let view: SpaceSceneOverviewInsetView

    private var previousBounds: SpaceSceneOverviewBounds?
    private var previousVisibility = false
    private weak var container: SpaceControlledSceneView?

    init(scene: SCNScene) {
        cameraNode = SpaceCameraNode()
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.projectionDirection = .vertical
        camera.zNear = 0.01
        camera.zFar = 10_000
        cameraNode.camera = camera
        let lookAt = SCNLookAtConstraint(target: cameraTarget)
        lookAt.isGimbalLockEnabled = true
        cameraNode.constraints = [lookAt]
        scene.rootNode.addChildNode(cameraTarget)
        scene.rootNode.addChildNode(cameraNode)
        view = SpaceSceneOverviewInsetView(scene: scene, pointOfView: cameraNode)
    }

    func connect(to sceneView: SpaceControlledSceneView) {
        container = sceneView
        sceneView.sceneOverview = view
        updateVisibility()
    }

    func update(bounds: SpaceSceneOverviewBounds, hasSharedPoints: Bool) {
        guard previousBounds != bounds || previousVisibility != hasSharedPoints else { return }
        previousBounds = bounds
        previousVisibility = hasSharedPoints
        view.isAvailableToShow = hasSharedPoints && !bounds.isEmpty
        if hasSharedPoints, !bounds.isEmpty {
            _ = SpaceSceneCameraController.frame(
                points: bounds.framingPositions,
                cameraNode: cameraNode,
                target: cameraTarget
            )
        }
        updateVisibility()
    }

    private func updateVisibility() {
        guard let container else { return }
        view.isHidden = !view.isAvailableToShow || container.bounds.width < 620 || container.bounds.height < 380
        container.needsLayout = true
    }
}
