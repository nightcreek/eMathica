// Bounded exact topology lab, independent of display resolution.
struct LabRect {
    let x0: Int, y0: Int, x1: Int, y1: Int
    let sides: [Bool] // left, bottom, right, top
    init(_ x0:Int,_ y0:Int,_ x1:Int,_ y1:Int,_ sides:[Bool] = [true,true,true,true]) {
        self.x0=x0;self.y0=y0;self.x1=x1;self.y1=y1;self.sides=sides
    }
    var valid: Bool {
        sides.count == 4 && x0 < x1 && y0 < y1 &&
        [x0,y0,x1,y1].allSatisfy { (-10_000...10_000).contains($0) }
    }
    func containsDoubled(_ x:Int,_ y:Int) -> Bool {
        (x > 2*x0 || (x == 2*x0 && sides[0])) &&
        (y > 2*y0 || (y == 2*y0 && sides[1])) &&
        (x < 2*x1 || (x == 2*x1 && sides[2])) &&
        (y < 2*y1 || (y == 2*y1 && sides[3]))
    }
}

indirect enum LabSet {
    case rect(LabRect)
    case union(LabSet,LabSet), intersection(LabSet,LabSet), difference(LabSet,LabSet)

    func leaves(into output: inout [LabRect], depth:Int = 0) -> Bool {
        guard depth <= 32, output.count < 32 else { return false }
        switch self {
        case .rect(let rect):
            guard rect.valid else { return false }
            output.append(rect); return true
        case .union(let a,let b),.intersection(let a,let b),.difference(let a,let b):
            return a.leaves(into:&output,depth:depth+1) && b.leaves(into:&output,depth:depth+1)
        }
    }
    func evaluate(_ x:Int,_ y:Int) -> Bool {
        switch self {
        case .rect(let r): r.containsDoubled(x,y)
        case .union(let a,let b): a.evaluate(x,y) || b.evaluate(x,y)
        case .intersection(let a,let b): a.evaluate(x,y) && b.evaluate(x,y)
        case .difference(let a,let b): a.evaluate(x,y) && !b.evaluate(x,y)
        }
    }
}

struct RectilinearArrangement {
    let boundsX:[Int], boundsY:[Int]
    let accepted:[Bool]
    var width:Int { boundsX.count*2-1 }
    var height:Int { boundsY.count*2-1 }
    var probes:Int { accepted.count }

    init?(_ expression:LabSet) {
        var leaves:[LabRect]=[]
        guard expression.leaves(into:&leaves) else { return nil }
        func axes(_ raw:[Int]) -> [Int] {
            let sorted = Set(raw).sorted()
            return [sorted[0]-1] + sorted + [sorted[sorted.count-1]+1]
        }
        let xs = axes(leaves.flatMap { [$0.x0,$0.x1] })
        let ys = axes(leaves.flatMap { [$0.y0,$0.y1] })
        func representatives(_ axes:[Int]) -> [Int] {
            var values:[Int]=[]
            for i in axes.indices {
                if i > 0 { values.append(axes[i-1]+axes[i]) }
                values.append(2*axes[i])
            }
            return values
        }
        let xx=representatives(xs), yy=representatives(ys)
        self.boundsX=xs; self.boundsY=ys
        self.accepted=yy.flatMap { y in xx.map { expression.evaluate($0,y) } }
    }
    func containsDoubled(_ x:Int,_ y:Int) -> Bool {
        func whereOn(_ point:Int,_ breaks:[Int]) -> Int? {
            for i in breaks.indices {
                let endpoint=2*breaks[i]
                if point == endpoint { return i*2 }
                if point < endpoint { return i == 0 ? nil : i*2-1 }
            }
            return nil
        }
        guard let i=whereOn(x,boundsX),let j=whereOn(y,boundsY) else { return false }
        return accepted[j*width+i]
    }
    var area:Int {
        var total=0
        for y in 0..<(boundsY.count-1) {
            for x in 0..<(boundsX.count-1) where accepted[(2*y+1)*width+(2*x+1)] {
                total += (boundsY[y+1]-boundsY[y])*(boundsX[x+1]-boundsX[x])
            }
        }
        return total
    }
    func countComponents(_ included:Bool) -> Int {
        var visited=Array(repeating:false,count:accepted.count)
        var count=0
        for i in accepted.indices where accepted[i] == included && !visited[i] {
            count += 1
            visited[i]=true
            var pending=[i]
            while let next=pending.popLast() {
                let x=next%width,y=next/width
                // Diagonal incidence exists only between a face and its own vertex.
                // Two neighboring edges must not cross a missing shared vertex.
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let xx=x+dx,yy=y+dy
                        guard xx>=0,yy>=0,xx<width,yy<height else { continue }
                        if dx != 0 && dy != 0 && x%2 != y%2 { continue }
                        let j=yy*width+xx
                        if accepted[j] == included && !visited[j] {
                            visited[j]=true; pending.append(j)
                        }
                    }
                }
            }
        }
        return count
    }
    var holes:Int { countComponents(false)-1 } // padding provides one connected exterior
}
