#if os(macOS)
import CoreGraphics
import Foundation
import Testing
@testable import PlaneRegionLab

@MainActor
struct RegionSeamTests {
    @Test func screenshotPoseUsesOneFillContourAndNoInteriorSliver() {
        guard #available(macOS 14,*) else { return }
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:262,height:254),zoom:43.5*8/254,shift:CGSize(width:-46,height:97))
        let picture=V.projection(p,example:.epigraph,operation:.intersection)
        var contours=0
        picture.fill.forEach { if case .move = $0 { contours+=1 } }
        #expect(contours==1)
        let x0=exp(-1.0)
        for step in -64...64 {
            let x=x0+Double(step)/8192
            for y in [0.71,0.8,1.5,3.0] {
                #expect(picture.fill.contains(p.point(x,y)))
            }
        }
        #expect(!picture.fill.contains(p.point(-0.02,1.2)))
        #expect(!picture.fill.contains(p.point(x0,0.67)))
    }

    @Test func bitmapFillHasNoDarkPixelAlongTheInternalJoin() throws {
        guard #available(macOS 14,*) else { return }
        typealias V=PlaneRegionTestView
        let p=V.Projection(size:CGSize(width:262,height:254),zoom:43.5*8/254,shift:CGSize(width:-46.37,height:97.25))
        let picture=V.projection(p,example:.epigraph,operation:.intersection)
        for density in [1,2] {
            let w=262*density,h=254*density
            var raw=[UInt8](repeating:0,count:w*h)
            try raw.withUnsafeMutableBytes { bytes in
                let ctx=try #require(CGContext(data:bytes.baseAddress,width:w,height:h,bitsPerComponent:8,
                    bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue))
                ctx.setShouldAntialias(true)
                ctx.translateBy(x:0,y:CGFloat(h))
                ctx.scaleBy(x:CGFloat(density),y:-CGFloat(density))
                ctx.addPath(picture.fill.cgPath);ctx.setFillColor(gray:1,alpha:1);ctx.fillPath()
            }
            let column=Int(p.point(exp(-1.0),1).x*Double(density))
            for row in [75,100,125,150,175] {
                let pixels=raw[(row*density*w+column-3)...(row*density*w+column+3)]
                #expect(pixels.allSatisfy{$0==255})
            }
        }
    }

    @Test func curveFollowsAnalyticBoundaryAtOrdinaryAndHighZoom() {
        guard #available(macOS 14,*) else { return }
        typealias V=PlaneRegionTestView
        let probes:[(V.Projection,[Double])] = [
            (.init(size:CGSize(width:262,height:254),zoom:43.5*8/254,shift:CGSize(width:-46,height:97)),[0.0003,0.002,0.01,0.05,0.2,0.368,0.8,1.1]),
            (.init(size:CGSize(width:820,height:640),zoom:4.7,shift:CGSize(width:-375,height:88)),[0.0003,0.002,0.01,0.025,0.05,0.11,0.25,0.37,0.6,0.95])
        ]
        for (p,xs) in probes {
            let picture=V.projection(p,example:.epigraph,operation:.intersection)
            for x in xs {
                let expected=pow(x,x), tolerance=0.38/p.scale
                #expect(picture.fill.contains(p.point(x,expected+tolerance)))
                #expect(!picture.fill.contains(p.point(x,expected-tolerance)))
            }
        }
    }
}
#endif
