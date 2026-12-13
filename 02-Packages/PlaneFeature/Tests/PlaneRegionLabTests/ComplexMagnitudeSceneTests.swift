#if os(macOS)
import AppKit
import CanvasApple
import SceneKit
import Testing
@testable import PlaneRegionLab

@MainActor
struct ComplexMagnitudeSceneTests {
    @Test func sceneInstallsModulusMeshAndReducedMotionImmediatelyEnablesOrbit() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        view.pointOfView = scene.camera
        let region = ComplexMagnitudeRegion(function: .squarePlusOne, q: 0.2, relation: .less)
        let reset = UUID()
        scene.update(region: region, tint: .systemPink, reset: reset, in: view)
        let mesh = try #require(scene.surface.childNode(withName: "plane-complex-modulus-mesh", recursively: false))
        let geometry = try #require(mesh.geometry)
        let tinted = try #require(scene.surface.childNode(withName: "plane-complex-modulus-tint", recursively: false)?.geometry)
        #expect((geometry.elements.first?.primitiveCount ?? 0) > 0)
        #expect((tinted.elements.first?.primitiveCount ?? 0) > 0)
        #expect(scene.plainSurface.opacity == 0)
        #expect(scene.box.opacity == 0)
        #expect(scene.surface.scale.y < 0.02)
        #expect(scene.camera.camera?.usesOrthographicProjection == true)
        scene.enterSpatialView(in: view, animated: false)
        #expect(scene.box.opacity == 1)
        #expect(scene.plainSurface.opacity == 1)
        #expect(scene.surface.scale.y == 1)
        #expect(view.interactionsEnabled)
        #expect(!view.allowsCameraControl)
        scene.update(region: region, tint: .systemPink, reset: reset, in: view)
        #expect(scene.surface.childNode(withName: "plane-complex-modulus-mesh", recursively: false) === mesh)
    }

    @Test func wireframeIsCenteredUnitAspectAndUnaffectedByModulusRange() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        let wire = try #require(scene.box.childNode(withName: "plane-complex-fixed-cube", recursively: false))
        func checkCube() {
            let (lo, hi) = wire.boundingBox
            #expect(lo.x == -2 && lo.y == -2 && lo.z == -2)
            #expect(hi.x == 2 && hi.y == 2 && hi.z == 2)
            #expect(wire.simdScale == SIMD3(repeating: 1))
            #expect(scene.box.simdScale == SIMD3(repeating: 1))
            #expect(scene.box.simdPosition == .zero)
            #expect(scene.surface.position.y == -2)
        }
        let reset = UUID()
        checkCube()
        scene.enterSpatialView(in: view, animated: false)
        for region in [
            ComplexMagnitudeRegion(function: .squarePlusOne, q: 0.2, relation: .less),
            ComplexMagnitudeRegion(function: .identity, q: 16, relation: .lessOrEqual),
        ] {
            scene.update(region: region, tint: .systemPink, reset: reset, in: view)
            checkCube()
            let geometry = try #require(scene.plainSurface.geometry)
            let (lo, hi) = geometry.boundingBox
            #expect(lo.x >= -2 && hi.x <= 2 && lo.z >= -2 && hi.z <= 2)
            #expect(lo.y >= 0 && hi.y <= 4)
        }
        let target = view.defaultCameraController.target
        #expect(target.x == 0 && target.y == 0 && target.z == 0)
        #expect(!view.defaultCameraController.automaticTarget)
    }

    @Test func wheelAndPinchRemapContentWithoutMovingOrResizingTheCube() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        view.pointOfView = scene.camera
        let region = ComplexMagnitudeRegion(function: .squarePlusOne, q: 0.2, relation: .less)
        let reset = UUID()
        var scale = 1.0
        view.onZoom = { factor in
            scale = ComplexMagnitudePlotRange.scaled(scale, by: factor)
            scene.update(region: region, tint: .systemPink, reset: reset, in: view,
                         range: ComplexMagnitudePlotRange(region, scale: scale))
        }
        scene.update(region: region, tint: .systemPink, reset: reset, in: view)
        scene.enterSpatialView(in: view, animated: false)
        let cameraBefore = scene.camera.simdTransform
        let projectionBefore = scene.camera.camera?.orthographicScale
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene.scene
        renderer.pointOfView = scene.camera
        renderer.autoenablesDefaultLighting = true
        func capture() -> NSImage {
            renderer.snapshot(atTime: 0, with: CGSize(width: 560, height: 420), antialiasingMode: .multisampling4X)
        }
        let beforeImage = capture()
        let cornerBefore = renderer.projectPoint(SCNVector3(2, 2, 2))
        let meshBefore = try #require(scene.plainSurface.geometry)
        let cube = try #require(scene.box.childNode(withName: "plane-complex-fixed-cube", recursively: false))
        view.scroll(by: 20)
        #expect(scale < 1)
        let afterScroll = scale
        view.magnify(by: 0.15)
        #expect(scale < afterScroll)
        #expect(scene.plainSurface.geometry !== meshBefore)
        let afterImage = capture()
        let cornerAfter = renderer.projectPoint(SCNVector3(2, 2, 2))
        #expect(cornerBefore.x == cornerAfter.x && cornerBefore.y == cornerAfter.y && cornerBefore.z == cornerAfter.z)
        #expect(scene.camera.camera?.orthographicScale == projectionBefore)
        let cameraNow = scene.camera.simdTransform
        #expect(cameraNow.columns.0 == cameraBefore.columns.0 && cameraNow.columns.1 == cameraBefore.columns.1)
        #expect(cameraNow.columns.2 == cameraBefore.columns.2 && cameraNow.columns.3 == cameraBefore.columns.3)
        #expect(cube.simdScale == SIMD3(repeating: 1))
        #expect(beforeImage.tiffRepresentation != afterImage.tiffRepresentation)
        view.onZoom = nil
        let beforeOrbit = scene.camera.simdPosition
        view.onOrbit?(30, 0)
        #expect(scene.camera.simdPosition != beforeOrbit)
        #expect(scene.camera.camera?.orthographicScale == projectionBefore)
        if let path = ProcessInfo.processInfo.environment["EMATHICA_SCENE_CHECK_DIR"] {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            for (name, frame) in [("zoom-before", beforeImage), ("zoom-after", afterImage)] {
                let data = try #require(frame.tiffRepresentation)
                let bitmap = try #require(NSBitmapImageRep(data: data))
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: directory.appendingPathComponent(name + ".png"))
            }
        }
    }

    @Test func rendersDifferentFlatAndSpatialFramesOffscreen() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene.scene
        renderer.pointOfView = scene.camera
        renderer.autoenablesDefaultLighting = true
        scene.update(region: .init(function: .squarePlusOne, q: 0.2, relation: .less),
                     tint: .systemPink, reset: UUID(), in: view)
        func frame() throws -> Data {
            let image = renderer.snapshot(atTime: 0, with: CGSize(width: 560, height: 420),
                                          antialiasingMode: .multisampling4X)
            return try #require(image.tiffRepresentation)
        }
        let flat = try frame()
        scene.enterSpatialView(in: view, animated: false)
        let spatial = try frame()
        #expect(flat != spatial)
        if let path = ProcessInfo.processInfo.environment["EMATHICA_SCENE_CHECK_DIR"] {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            for (name, tiff) in [("flat", flat), ("space", spatial)] {
                let bitmap = try #require(NSBitmapImageRep(data: tiff))
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: directory.appendingPathComponent(name + ".png"))
            }
        }
    }

    @Test func motionStartsFlatAndCanBeInterruptedWithoutLeavingOrbitLocked() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        scene.enterSpatialView(in: view, animated: true)
        #expect(!view.interactionsEnabled)
        #expect(!view.allowsCameraControl)
        #expect(scene.box.opacity == 0)
        #expect(scene.surface.scale.y < 0.02)
        scene.setSpatial(true, in: view, animated: false, didReturn: {})
        #expect(view.interactionsEnabled)
        #expect(!view.allowsCameraControl)
        #expect(scene.box.opacity == 1)
        #expect(scene.plainSurface.opacity == 1)
        #expect(scene.surface.scale.y == 1)
    }
    @Test func returnFromOrbitFlattensSceneBeforeHandingBackToPlane() async throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        view.pointOfView = scene.camera
        let overhead = scene.camera.simdPosition
        scene.enterSpatialView(in: view, animated: false)
        view.onOrbit?(40, 12)
        #expect(scene.camera.simdPosition != overhead)
        var completions = 0
        scene.setSpatial(false, in: view, animated: true) { completions += 1 }
        #expect(!view.interactionsEnabled)
        #expect(completions == 0)
        let deadline = ContinuousClock.now + .seconds(3)
        while completions == 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(completions == 1)
        #expect(scene.camera.simdPosition == overhead)
        #expect(scene.box.opacity == 0)
        #expect(scene.surface.scale.y < 0.02)
        #expect(!view.isPlaying)
    }

    @Test func reopeningCancelsReturnAndReducedMotionSnapsToSelectedMode() async throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        scene.enterSpatialView(in: view, animated: false)
        var returned = false
        scene.setSpatial(false, in: view, animated: true) { returned = true }
        try await Task.sleep(for: .milliseconds(80))
        scene.setSpatial(true, in: view, animated: true) {}
        scene.setSpatial(true, in: view, animated: false) {}
        try await Task.sleep(for: .milliseconds(560))
        #expect(!returned)
        #expect(view.interactionsEnabled)
        #expect(scene.surface.scale.y == 1)
        scene.setSpatial(false, in: view, animated: false) {}
        #expect(!view.interactionsEnabled)
        #expect(scene.box.opacity == 0)
        #expect(scene.surface.scale.y < 0.02)
    }

    @Test func switchingSystemAppearanceUpdatesNativeAndOffscreenSceneBackground() throws {
        guard #available(macOS 14.0, *) else { return }
        let scene = ComplexMagnitudeScene()
        let view = ComplexMagnitudeViewport()
        view.scene = scene.scene
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = scene.scene
        renderer.pointOfView = scene.camera
        for isDark in [false, true, false] {
            let color = CalculatorCanvasPalette.background(isDark: isDark)
            scene.setBackground(color, in: view)
            #expect(view.backgroundColor == color)
            #expect(scene.scene.background.contents as? NSColor == color)
            let image = renderer.snapshot(atTime: 0, with: CGSize(width: 160, height: 120), antialiasingMode: .none)
            let data = try #require(image.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: data))
            let corner = try #require(bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
            #expect(isDark ? corner.redComponent < 0.30 : corner.redComponent > 0.90)
        }
    }

}
#endif
