import Foundation
import Testing
@testable import PlaneRegionLab

struct ComplexMagnitudeSurfaceTests {
    @Test func samplesCorrectHeightsAndIncludesBothSquarePlusOneMinima() throws {
        let model = ComplexMagnitudeRegion(function:.squarePlusOne,q:0.2,relation:.less)
        let mesh = ComplexMagnitudeSurface(model)
        let vertices = mesh.faces.flatMap(\.vertices)
        #expect(mesh.faces.count <= 1400)
        #expect(vertices.contains(.init(re:0,im:1,height:0)))
        #expect(vertices.contains(.init(re:0,im:-1,height:0)))
        #expect(vertices.contains(.init(re:0,im:0,height:1)))
        #expect(vertices.allSatisfy { p in
            let expected = hypot(1+p.re*p.re-p.im*p.im,2*p.re*p.im)
            return p.height.isFinite && abs(p.height-expected) < 1e-12
        })
        let tinted = mesh.faces.filter { !$0.tint.isEmpty }
        #expect(tinted.contains { $0.tint.allSatisfy { $0.im > 0 } })
        #expect(tinted.contains { $0.tint.allSatisfy { $0.im < 0 } })
        #expect(tinted.allSatisfy { face in
            (face.tint.allSatisfy { $0.im > 0 } || face.tint.allSatisfy { $0.im < 0 }) &&
                face.tint.allSatisfy { $0.height <= model.q }
        })
    }

    @Test func modulusConeThresholdNeverChangesActualHeightAndEmptySetsDoNotTint() {
        let model = ComplexMagnitudeRegion(function:.identity,q:1,relation:.lessOrEqual)
        let surface = ComplexMagnitudeSurface(model)
        #expect(surface.faces.contains { !$0.tint.isEmpty })
        #expect(surface.faces.contains { $0.tint.isEmpty })
        #expect(surface.faces.flatMap(\.vertices).allSatisfy { abs($0.height-hypot($0.re,$0.im)) < 1e-12 })
        for q in [-1.0,0] {
            let zero = ComplexMagnitudeRegion(function:.identity,q:q,relation:.lessOrEqual)
            #expect(ComplexMagnitudeSurface(zero).faces.allSatisfy { $0.tint.isEmpty })
        }
    }

    @Test func cameraBeginsOverheadWithCorrectAxesAndEndsInSpaceDiagonalPose() {
        let flat = ComplexMagnitudeScenePose.plane
        let spatial = ComplexMagnitudeScenePose.space
        let overhead = flat.position(distance: 8)
        #expect(abs(overhead.x) < 1e-12)
        #expect(abs(overhead.y - 8) < 1e-12)
        #expect(abs(overhead.z) < 1e-12)
        #expect(flat.up == SIMD3(0, 0, -1))
        #expect(flat.surfaceHeightFactor < 0.02)
        #expect(flat.boxOpacity == 0)
        let offset = spatial.position(distance: 8) - spatial.target
        #expect(abs(offset.x - offset.z) < 1e-12)
        #expect(abs(offset.y / offset.x - 0.72) < 1e-12)
        #expect(spatial.surfaceHeightFactor == 1)
        #expect(spatial.boxOpacity == 1)
    }

    @Test func changingMathRangeClipsContoursAndSurfaceToTheFixedVolume() {
        let region = ComplexMagnitudeRegion(function: .squarePlusOne, q: 0.2, relation: .less)
        for scale in [0.125, 0.5, 1.0, 3.0, 8.0] {
            let range = ComplexMagnitudePlotRange(region, scale: scale)
            let mesh = ComplexMagnitudeSurface(region, range: range)
            let visible = mesh.faces.flatMap { $0.tint + $0.remainder }
            #expect(visible.allSatisfy {
                abs($0.re) <= range.extent + 1e-12
                    && abs($0.im) <= range.extent + 1e-12 && $0.height <= range.top + 1e-12
            })
            if scale < 0.5 { #expect(!mesh.faces.flatMap(\.vertices).contains { abs($0.im) >= 1 }) }
            let endpoints = range.clippedEdge(
                .init(re: -2 * range.extent, im: 0), .init(re: 2 * range.extent, im: 0)
            )
            #expect(endpoints.count == 2)
            if let first = endpoints.first, let last = endpoints.last {
                #expect(abs(first.re + range.extent) <= 8 * range.extent.ulp)
                #expect(abs(last.re - range.extent) <= 8 * range.extent.ulp)
                #expect(first.im == 0 && last.im == 0)
            }
        }
        #expect(ComplexMagnitudePlotRange.scaled(1, by: 100) == 8)
        #expect(ComplexMagnitudePlotRange.scaled(1, by: 0.001) == 0.125)
        #expect(ComplexMagnitudePlotRange.scaled(1, by: .nan) == 1)
    }

    @Test func tintedAndUntintedPolygonsPartitionEveryTriangle() {
        func area(_ polygon: [ComplexMagnitudeSurface.Vertex]) -> Double {
            abs(polygon.indices.reduce(0.0) { sum, i in
                let a = polygon[i], b = polygon[(i+1)%polygon.count]
                return sum + a.re*b.im - b.re*a.im
            }) / 2
        }
        for q in [0.0, 0.2, 0.75] {
            let mesh = ComplexMagnitudeSurface(.init(function: .squarePlusOne, q: q, relation: .lessOrEqual))
            for face in mesh.faces {
                #expect(abs(area(face.tint) + area(face.remainder) - area(face.vertices)) < 1e-13)
                #expect(face.remainder.allSatisfy { $0.height >= q })
            }
        }
    }
}
