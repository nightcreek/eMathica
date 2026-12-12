// A closed star-shaped curve is {(r, angle) : r² = q(angle)} with
// positive q, periodic and piecewise affine in angle fraction.
struct RadialCurveArrangement {
    struct Sector {
        let a0:Int64,a1:Int64,b0:Int64,b1:Int64
        let crossing:(num:Int64,den:Int64)?
        var coincident:Bool { a0 == b0 && a1 == b1 }
        init(_ a0:Int64,_ a1:Int64,_ b0:Int64,_ b1:Int64) {
            self.a0=a0;self.a1=a1;self.b0=b0;self.b1=b1
            let d0=a0-b0,d1=a1-b1
            if (d0<0 && d1>0) || (d0>0 && d1<0) {
                self.crossing=(abs(d0),abs(d1-d0))
            } else { self.crossing=nil }
        }
        // -1 means A is nearer the origin; positive means B is nearer.
        // Boundary ordering is constant on each angular part.
        func order(_ p:Int64,_ q:Int64) -> Int64 {
            let left=a0-b0,right=a1-b1
            if p == 0 { return left.signum() }
            if p == q { return right.signum() }
            if let crossing {
                let side=p*crossing.den-crossing.num*q
                return side == 0 ? 0 : (side < 0 ? left.signum() : right.signum())
            }
            return (left == 0 ? right : left).signum()
        }
    }

    let sectors:[Sector]
    let closedA:Bool,closedB:Bool
    init?(a:[Int64],b:[Int64],closedA:Bool,closedB:Bool) {
        guard (3...64).contains(a.count),a.count==b.count,
              a.allSatisfy({ (1...1000).contains($0) }),
              b.allSatisfy({ (1...1000).contains($0) }) else { return nil }
        self.closedA=closedA;self.closedB=closedB
        self.sectors=a.indices.map { i in
            let j=(i+1)%a.count
            return Sector(a[i],a[j],b[i],b[j])
        }
    }
    var crossings:Int { sectors.count(where: { $0.crossing != nil }) }
    var angularParts:Int { sectors.count+crossings }

    // Query exact polar coordinates within the input limits.
    // Missing/invalid inputs return nil rather than becoming outside.
    func membership(_ op:FaceBoolean,sector index:Int,p:Int64,q:Int64,rNum:Int64,rDen:Int64) -> Bool? {
        guard sectors.indices.contains(index),(1...1_000_000).contains(q),
              (0...q).contains(p),(1...1_000_000).contains(rDen),(0...1_000_000_000).contains(rNum) else { return nil }
        let s=sectors[index]
        let ordering=s.order(p,q)
        let lowIsA=ordering<=0
        let low0=lowIsA ? s.a0:s.b0,low1=lowIsA ? s.a1:s.b1
        let high0=lowIsA ? s.b0:s.a0,high1=lowIsA ? s.b1:s.a1
        let lowDelta=rNum*q-rDen*((q-p)*low0+p*low1)
        if lowDelta<0 { return op.accepts(true,true) }
        if ordering==0 {
            return lowDelta==0 ? op.accepts(closedA,closedB) : op.accepts(false,false)
        }
        let lc=lowIsA ? closedA:closedB,hc=lowIsA ? closedB:closedA
        let state:(Bool,Bool)
        if lowDelta==0 { state=(lc,true) }
        else {
            let highDelta=rNum*q-rDen*((q-p)*high0+p*high1)
            state=(false,highDelta<0 || (highDelta==0 && hc))
        }
        return lowIsA ? op.accepts(state.0,state.1) : op.accepts(state.1,state.0)
    }
}
