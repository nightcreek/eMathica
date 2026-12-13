import AppKit
import SceneKit

final class SpaceSceneOverviewInsetView: NSView {
    private let sceneView: SCNView
    private let title = NSTextField(labelWithString: "Overview · all objects")
    var isAvailableToShow = false

    init(scene: SCNScene, pointOfView: SCNNode) {
        sceneView = SCNView(frame: .zero, options: nil)
        super.init(frame: NSRect(x: 12, y: 12, width: 180, height: 96))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.masksToBounds = true

        title.textColor = .secondaryLabelColor
        title.font = .systemFont(ofSize: 11, weight: .medium)
        title.alignment = .left
        addSubview(title)

        sceneView.scene = scene
        sceneView.pointOfView = pointOfView
        sceneView.allowsCameraControl = false
        sceneView.autoenablesDefaultLighting = true
        sceneView.antialiasingMode = .multisampling2X

        addSubview(sceneView)
    }

    func applyCalculatorBackground(_ color: NSColor) {
        sceneView.backgroundColor = color
        layer?.backgroundColor = color.cgColor
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        title.frame = NSRect(x: 8, y: bounds.height - 22, width: bounds.width - 16, height: 16)
        sceneView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 24)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
