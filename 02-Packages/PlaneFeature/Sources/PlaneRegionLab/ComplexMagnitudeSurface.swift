import Foundation

/// View-only ranges, independent of the camera and the shared SceneKit plot box.
struct ComplexMagnitudePlotRange: Equatable {
    let extent: Double
    let top: Double

    init(_ region: ComplexMagnitudeRegion, scale: Double = 1) {
        let base: Double
        let baseHeight: Double
        switch region.function {
        case .identity:
            base = max(1.65, region.q * 1.25)
            baseHeight = hypot(base, base)
        case .squarePlusOne:
            base = 1.65
            baseHeight = max(1 + base * base, hypot(1, 2 * base * base))
        }
        let bounded = Self.scaled(1, by: scale)
        extent = base * bounded
        top = baseHeight * bounded
    }

    static func scaled(_ scale: Double, by factor: Double) -> Double {
        guard factor.isFinite, factor > 0 else { return scale }
        return min(8, max(0.125, scale * factor))
    }

    func contains(_ point: ComplexMagnitudeRegion.Point) -> Bool {
        abs(point.re) <= extent && abs(point.im) <= extent
    }

    /// Clip existing contour edges to the x–y display square, without drawing
    /// the artificial viewport edge as part of the inequality boundary.
    func clippedEdge(_ a: ComplexMagnitudeRegion.Point, _ b: ComplexMagnitudeRegion.Point)
        -> [ComplexMagnitudeRegion.Point] {
        var enter = 0.0, leave = 1.0
        for (value, delta) in [(a.re, b.re-a.re), (a.im, b.im-a.im)] {
            if delta == 0 {
                guard abs(value) <= extent else { return [] }
            } else {
                let t0 = (-extent-value)/delta, t1 = (extent-value)/delta
                enter = max(enter, min(t0,t1))
                leave = min(leave, max(t0,t1))
                guard enter < leave else { return [] }
            }
        }
        return [enter,leave].map { t in .init(re: a.re+(b.re-a.re)*t, im: a.im+(b.im-a.im)*t) }
    }
}

/// A bounded visualization of (Re z, Im z, |F(z)|), not a set-membership authority.
struct ComplexMagnitudeSurface {
    struct Vertex: Equatable {
        let re: Double
        let im: Double
        let height: Double
    }
    struct Face {
        let vertices: [Vertex]
        /// Polygon on the linearly interpolated face strictly below the cut, with
        /// the drawn edge treated separately from membership.
        let tint: [Vertex]
        let remainder: [Vertex]
    }

    let extent: Double
    let top: Double
    let faces: [Face]

    init(_ region: ComplexMagnitudeRegion, range requestedRange: ComplexMagnitudePlotRange? = nil) {
        let range = requestedRange ?? ComplexMagnitudePlotRange(region)
        extent = range.extent
        top = range.top
        let bound = extent
        // Keep exact characteristic knots only when they are inside the viewport.
        let knots = (-12...12).map { bound * Double($0) / 12 }
        let extraKnots: [Double] = region.function == .squarePlusOne && bound >= 1 ? [-1, 1] : []
        let coordinates = Array(Set(knots + extraKnots)).sorted()
        let grid = coordinates.map { im in
            coordinates.map { re in Vertex(re:re,im:im,height:region.magnitude(at:.init(re:re,im:im))) }
        }
        var triangles: [Face] = []
        for j in 0..<(coordinates.count-1) {
            for i in 0..<(coordinates.count-1) {
                let a = grid[j][i], b = grid[j][i+1], c = grid[j+1][i+1], d = grid[j+1][i]
                for vertices in [[a,b,c],[a,c,d]] {
                    let colors = region.q > 0 && region.isSupported
                    let visible = vertices.allSatisfy { $0.height <= range.top } ? vertices
                        : Self.clip(vertices, at: range.top, lower: true)
                    let tint = colors ? Self.clip(visible, at: region.q, lower: true) : []
                    let remainder = colors ? Self.clip(visible, at: region.q, lower: false) : visible
                    triangles.append(Face(vertices: vertices, tint: tint, remainder: remainder))
                }
            }
        }
        faces = triangles
    }

    private static func clip(_ input: [Vertex], at q: Double, lower: Bool) -> [Vertex] {
        func contains(_ vertex: Vertex) -> Bool { (vertex.height < q) == lower }
        var result: [Vertex] = []
        for (index, a) in input.enumerated() {
            let b = input[(index+1)%input.count]
            if contains(a) { result.append(a) }
            if contains(a) != contains(b) {
                let t = (q-a.height)/(b.height-a.height)
                result.append(Vertex(re:a.re+(b.re-a.re)*t,im:a.im+(b.im-a.im)*t,height:q))
            }
        }
        return result.count >= 3 ? result : []
    }

}

/// Fixed presentation bounds, independent of both sampling domain and modulus threshold.
enum ComplexMagnitudePlotCube {
    static let halfExtent = 2.0
    static let edgeInset = 0.06
    static let floor = -halfExtent
    static let side = 2 * halfExtent

    // The surface's own origin is on the cube floor, so flattening never moves the cube.
    static func surfaceLocalPosition(
        _ point: ComplexMagnitudeSurface.Vertex, extent: Double, maximumHeight: Double
    ) -> SIMD3<Double> {
        let radialScale = (halfExtent - edgeInset) / extent
        return .init(point.re * radialScale, point.height / maximumHeight * (side - edgeInset),
                     -point.im * radialScale)
    }
}

/// Camera endpoints are display-only. A straight-down orthographic view preserves
/// the Re–Im projection; the elevated endpoint matches Space's diagonal camera.
struct ComplexMagnitudeScenePose: Equatable {
    let azimuth: Double
    let elevation: Double
    let surfaceHeightFactor: Double
    let boxOpacity: Double

    static let plane = Self(azimuth: 0, elevation: .pi / 2,
                            surfaceHeightFactor: 0.015, boxOpacity: 0)
    static let space = Self(azimuth: .pi / 4, elevation: atan(0.72 / sqrt(2)),
                            surfaceHeightFactor: 1, boxOpacity: 1)

    var target: SIMD3<Double> { .zero }
    var up: SIMD3<Double> { self == .plane ? .init(0, 0, -1) : .init(0, 1, 0) }

    func position(distance: Double) -> SIMD3<Double> {
        let horizontal = distance * cos(elevation)
        return .init(horizontal * sin(azimuth), distance * sin(elevation),
                     horizontal * cos(azimuth))
    }
}
