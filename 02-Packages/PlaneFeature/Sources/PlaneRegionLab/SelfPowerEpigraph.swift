import Foundation

// Numeric viewport topology for the open epigraph of x^x over x>0.
// This is not a generic implicit solver or a certified floating-point proof.
struct SelfPowerEpigraph {
    struct Viewport {
        let xmin:Double,xmax:Double,ymin:Double,ymax:Double
        var valid:Bool {
            [xmin,xmax,ymin,ymax].allSatisfy(\.isFinite) &&
            abs(xmin)<=1000 && abs(xmax)<=1000 && xmin<xmax && ymin<ymax
        }
    }
    enum LowerEdge: Equatable {
        case none, strictCurve, includedViewportBottom
    }
    struct Strip { let lo:Double,hi:Double,lower:LowerEdge }
    struct Root {
        let lo:Double,hi:Double,level:Double
        var estimate:Double { lo+(hi-lo)/2 }
    }
    struct Plan {
        let viewport:Viewport
        let strips:[Strip],roots:[Root]
        let domainStartsOpen:Bool
        let probeCount:Int
    }
    enum PointSide { case inside,outside,nearBoundary }

    static let turning = exp(-1.0)
    private static func g(_ x:Double)->Double {
        x==0 ? 0 : x*log(x) // at zero this is a one-sided limit only
    }
    static func side(_ x:Double,_ y:Double)->PointSide {
        guard x.isFinite,y.isFinite else { return .nearBoundary }
        guard x>0,y>0 else { return .outside }
        if x==1 { return y>1 ? .inside : .outside }
        let a=log(y),b=g(x)
        if !b.isFinite { return .outside }
        let delta=a-b
        let tolerance = max(a.ulp,b.ulp,Double.ulpOfOne)*8
        if abs(delta)<=tolerance { return .nearBoundary }
        return delta>0 ? .inside : .outside
    }
    static func plan(_ v:Viewport)->Plan? {
        guard v.valid else { return nil }
        if v.xmax<=0 { return .init(viewport:v,strips:[],roots:[],domainStartsOpen:false,probeCount:0) }
        let x0=max(0,v.xmin),x1=v.xmax
        let branches = x0 < turning && turning < x1 ? [x0,turning,x1] : [x0,x1]
        var marks=branches
        var brackets:[Root]=[]
        for edge in [v.ymin,v.ymax] where edge>0 {
            let level=log(edge)
            for i in 0..<(branches.count-1) {
                var lo=branches[i],hi=branches[i+1]
                let f0=g(lo)-level,f1=g(hi)-level
                guard (f0<0 && f1>0) || (f0>0 && f1<0) else { continue }
                for _ in 0..<80 {
                    let m=lo+(hi-lo)/2
                    if m==lo || m==hi { break }
                    let f=g(m)-level
                    if f==0 {
                        lo=max(lo,m.nextDown);hi=min(hi,m.nextUp);break
                    }
                    if (f>0)==(f0>0) { lo=m } else { hi=m }
                }
                let root=Root(lo:lo,hi:hi,level:edge)
                brackets.append(root)
                marks.append(root.estimate)
            }
        }
        marks=Set(marks).sorted()
        var strips:[Strip]=[]
        for (a,b) in zip(marks,marks.dropFirst()) {
            let mid=a+(b-a)/2
            guard mid>a,mid<b else { continue } // deferred sub-ULP numerical seam
            let value=g(mid)
            let kind:LowerEdge
            if v.ymax<=0 || value>=log(v.ymax) { kind = .none }
            else if v.ymin>0 && value<log(v.ymin) { kind = .includedViewportBottom }
            else { kind = .strictCurve }
            strips.append(.init(lo:a,hi:b,lower:kind))
        }
        return .init(viewport:v,strips:strips,roots:brackets,domainStartsOpen:x0==0,probeCount:strips.count)
    }
}
