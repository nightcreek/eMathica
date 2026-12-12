// Exact integer-input circle arrangement. Algebraic points are never rounded
// to decide topology. Generic curved arrangements are not inferred from it.
struct OffsetDisk: Sendable {
    let x:Int64,y:Int64,r:Int64,closed:Bool
    var valid:Bool {
        (-1000...1000).contains(x) && (-1000...1000).contains(y) && (1...1000).contains(r)
    }
}
struct OffsetDiskSplit: Sendable {
    enum Relation: String, CaseIterable, Sendable {
        case disjoint, exteriorTangent, secant, aInsideB, bInsideA
        case aInsideTangent, bInsideTangent, coincident
    }
    enum Face: Sendable { case aOnly,bOnly,both }
    enum Arc: Sendable { case aInsideB,aOutsideB,bInsideA,bOutsideA }
    // Coordinates: ((x,y) ± sqrt(discriminant)*(vx,vy)) / denominator.
    struct Contacts: Sendable {
        let x:Int64,y:Int64,vx:Int64,vy:Int64,discriminant:Int64,denominator:Int64
        var count:Int { discriminant == 0 ? 1 : 2 }
    }

    let relation:Relation
    let contacts:Contacts?
    let a:OffsetDisk,b:OffsetDisk

    init?(_ a:OffsetDisk,_ b:OffsetDisk) {
        guard a.valid && b.valid else { return nil }
        self.a=a;self.b=b
        let dx=b.x-a.x,dy=b.y-a.y,n=dx*dx+dy*dy
        let sum=a.r+b.r,diff=a.r-b.r
        if n==0 && diff==0 { relation = .coincident }
        else if n>sum*sum { relation = .disjoint }
        else if n==sum*sum { relation = .exteriorTangent }
        else if n<diff*diff { relation = diff<0 ? .aInsideB:.bInsideA }
        else if n==diff*diff { relation = diff<0 ? .aInsideTangent:.bInsideTangent }
        else { relation = .secant }

        switch relation {
        case .exteriorTangent,.aInsideTangent,.bInsideTangent,.secant:
            let m=n+a.r*a.r-b.r*b.r, den=2*n
            let rad=4*n*a.r*a.r-m*m
            guard den>0,rad>=0,(rad>0)==(relation == .secant) else { return nil }
            contacts = Contacts(x:den*a.x+m*dx,y:den*a.y+m*dy,vx:-dy,vy:dx,
                                discriminant:rad,denominator:den)
        default: contacts=nil
        }
    }
    func selectedInteriorFaces(_ op:FaceBoolean) -> [Face] {
        let available:[Face]
        switch relation {
        case .disjoint,.exteriorTangent: available=[.aOnly,.bOnly]
        case .secant: available=[.aOnly,.bOnly,.both]
        case .aInsideB,.aInsideTangent: available=[.bOnly,.both]
        case .bInsideA,.bInsideTangent: available=[.aOnly,.both]
        case .coincident: available=[.both]
        }
        return available.filter {
            switch $0 {
            case .aOnly: op.accepts(true,false)
            case .bOnly: op.accepts(false,true)
            case .both: op.accepts(true,true)
            }
        }
    }
    func includesContact(_ op:FaceBoolean) -> Bool? {
        guard contacts != nil else { return nil }
        return op.accepts(a.closed,b.closed)
    }
    func includesCoincidentCurve(_ op:FaceBoolean) -> Bool? {
        guard relation == .coincident else { return nil }
        return op.accepts(a.closed,b.closed)
    }
    func includesSecantArc(_ arc:Arc,_ op:FaceBoolean) -> Bool? {
        guard relation == .secant else { return nil }
        switch arc {
        case .aInsideB: return op.accepts(a.closed,true)
        case .aOutsideB: return op.accepts(a.closed,false)
        case .bInsideA: return op.accepts(true,b.closed)
        case .bOutsideA: return op.accepts(false,b.closed)
        }
    }
}
