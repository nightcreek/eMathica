#if os(macOS)
import Foundation
import MathSemantics
import SwiftUI
import SymbolicComputation

@available(macOS 14.0, *)
public struct PlaneRegionTestView: View {
    @Environment(\.dismiss) var dismiss
    enum Example:String,CaseIterable,Identifiable {
        case diskLine="参数圆盘与半平面", disks="偏心圆盘", rects="带洞的直边区域"
        case input="输入集合公式", radial="不规则闭合曲边", epigraph="y > x^x 且 x > 0", integral="多项式定积分"
        var id:String { rawValue }
    }
    @State private var firstFormula = "x²+y²<1"
    @State private var secondFormula = "x<0"
    @State private var submittedFormula: RegionLabFormula?
    @State private var formulaStatus = "输入两个不等式；绘制它们的交集。"
    @State private var example:Example = .diskLine
    @State private var operation:FaceBoolean = .intersection
    @State private var offset = 0.0
    @State private var slope = 0.0
    @State private var radius = 1.0
    @State private var zoom = 1.0
    @State private var closed = false
    @State private var shift = CGSize.zero
    @GestureState private var dragging = CGSize.zero
    @State private var from = 0.0
    @State private var to = 1.0
    public init() {}
    public var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("集合 / CAS 测试").font(.headline)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("示例",selection:$example) {
                ForEach(Example.allCases) { Text($0.rawValue).tag($0) }
            }.accessibilityIdentifier("region-lab-example")
            if example == .integral {
                Text("∫ (1+x)²/2 dx").font(.title2)
                HStack {
                    Stepper("下限 \(Int(from))",value:$from,in:-5...5,step:1)
                    Stepper("上限 \(Int(to))",value:$to,in:-5...5,step:1)
                }
                Text(integralValue).accessibilityIdentifier("region-lab-cas-result")
                Spacer(minLength: 180)
            } else {
                if example != .epigraph && example != .input {
                    Picker("操作",selection:$operation) {
                        Text("交集").tag(FaceBoolean.intersection)
                        Text("并集").tag(FaceBoolean.union)
                        Text("差集 A−B").tag(FaceBoolean.difference)
                    }.pickerStyle(.segmented)
                    Toggle("包含输入边界",isOn:$closed)
                }
                if example == .input {
                    HStack {
                        TextField("第一个不等式",text:$firstFormula).accessibilityIdentifier("region-formula-first")
                        Text("∩")
                        TextField("第二个不等式",text:$secondFormula).accessibilityIdentifier("region-formula-second")
                        Button("绘制",action:submitFormula).accessibilityIdentifier("region-formula-submit")
                    }.onSubmit(submitFormula)
                    Text(formulaStatus).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("region-formula-status")
                }
                if example == .diskLine {
                    HStack {
                        Stepper("r = \(radius, specifier:"%.2f")",value:$radius,in:0.25...3,step:0.25)
                        Stepper("m = \(slope, specifier:"%.2f")",value:$slope,in:-2...2,step:0.25)
                        Stepper("a = \(offset, specifier:"%.2f")",value:$offset,in:-3...3,step:0.25)
                    }
                }
                HStack {
                    Text("缩放")
                    Slider(value:$zoom,in:0.5...5)
                    Button("重置视口") { zoom=1;shift = .zero }
                }
                Text(label).font(.callout.monospaced())
                Canvas { context,size in
                    let p=Projection(size:size,zoom:zoom,shift:CGSize(width:shift.width+dragging.width,height:shift.height+dragging.height))
                    let picture=example == .input
                        ? Self.formulaProjection(p,submittedFormula)
                        : Self.projection(p,example:example,operation:operation,radius:radius,slope:slope,offset:offset,closed:closed)
                    var axes=Path()
                    axes.move(to:p.point(p.xmin,0));axes.addLine(to:p.point(p.xmax,0))
                    axes.move(to:p.point(0,p.ymin));axes.addLine(to:p.point(0,p.ymax))
                    context.stroke(axes,with:.color(.secondary.opacity(0.45)),lineWidth:1)
                    context.fill(picture.fill,with:.color(.blue.opacity(0.28)))
                    context.stroke(picture.references,with:.color(.secondary),style:StrokeStyle(lineWidth:1,dash:picture.dashed ? [5,4]:[]))
                    context.stroke(picture.solidReferences,with:.color(.secondary),lineWidth:1)
                    for point in picture.points {
                        context.fill(Path(ellipseIn:CGRect(x:point.x-3,y:point.y-3,width:6,height:6)),with:.color(.blue))
                    }
                }
                .gesture(DragGesture().updating($dragging) { value,state,_ in state=value.translation }
                    .onEnded { value in
                        shift.width=min(6000,max(-6000,shift.width+value.translation.width))
                        shift.height=min(6000,max(-6000,shift.height+value.translation.height))
                    })
                .accessibilityIdentifier("region-lab-canvas")
                .background(.quaternary.opacity(0.3)).clipped().frame(minHeight:320)
                Text("蓝色为填充，灰线为输入边界参考。屏幕路径是近似显示，不用于判定成员关系。").font(.caption).foregroundStyle(.secondary)
            }
            Text("公式输入仅覆盖已验证的两类；暂不读写文档，也不替换现有函数工作区。").font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(minWidth:640,minHeight:475)
    }
    private var label:String {
        switch example {
        case .input: "可输入圆盘与线性半平面，或 y > x^x 与 x > 0"
        case .diskLine: "(A) x²+y² \(closed ? "≤":"<") r²    (B) x+my \(closed ? "≤":"<") a"
        case .disks: "(A) 圆心 (−1,0)，半径 2    (B) 圆心 (1,0)，半径 2"
        case .rects: "(A) 外框 [−3,3]²    (B) 内框 [−1,1]²"
        case .radial: "(A)、(B) 同中心不规则闭合曲边"
        case .epigraph: "y > x^x 且 x > 0（不含 x=0 或曲线）"
        case .integral: "有理多项式定积分"
        }
    }
    private func submitFormula() {
        do {
            submittedFormula=try RegionLabFormula.parse(firstFormula,secondFormula)
            formulaStatus="已绘制此输入。"
        } catch let error as RegionLabFormula.InputFailure {
            submittedFormula=nil
            formulaStatus=error.message
        } catch {
            submittedFormula=nil
            formulaStatus="公式无法转换；没有绘制结果。"
        }
    }
    private static func exact(_ n:Int64,_ d:Int64=1) -> ExactNumber {
        // Only bounded literals and quarter-step controls call this helper.
        try! ExactNumber(numerator:n,denominator:d)
    }
    private var integralValue:String {
        let r=SymbolicComputationEngine().integrateDeclaredPolynomialForTesting(
            coefficients:[0:Self.exact(1,2),1:Self.exact(1),2:Self.exact(1,2)],from:Self.exact(Int64(from)),to:Self.exact(Int64(to)))
        guard let value=r.value else { return "未完成：\(r.status)" }
        return value.denominator==1 ? "精确值：\(value.numerator)" : "精确值：\(value.numerator)/\(value.denominator)"
    }
    struct Projection {
        let size:CGSize, scale:Double, scaleY:Double, ox:Double, oy:Double
        init(size:CGSize,zoom:Double,shift:CGSize) {
            self.size=size;scale=max(1,min(size.width,size.height)/8*zoom)
            scaleY=scale;ox=size.width/2+shift.width;oy=size.height/2+shift.height
        }
        init(size:CGSize,x:ClosedRange<Double>,y:ClosedRange<Double>) {
            self.size=size
            scale=size.width/(x.upperBound-x.lowerBound)
            scaleY=size.height/(y.upperBound-y.lowerBound)
            ox = -x.lowerBound*scale
            oy = y.upperBound*scaleY
        }
        var xmin:Double { -ox/scale }
        var xmax:Double { (size.width-ox)/scale }
        var ymin:Double { (oy-size.height)/scaleY }
        var ymax:Double { oy/scaleY }
        func point(_ x:Double,_ y:Double)->CGPoint { CGPoint(x:ox+x*scale,y:oy-y*scaleY) }
        func rect(_ x0:Double,_ y0:Double,_ x1:Double,_ y1:Double)->CGRect {
            CGRect(x:ox+x0*scale,y:oy-y1*scaleY,width:max(0,x1-x0)*scale,height:max(0,y1-y0)*scaleY)
        }
    }
    struct Picture {
        var fill=Path()
        var references=Path()
        var solidReferences=Path()
        var points:[CGPoint]=[]
        var dashed=true
    }
    private static func polygon(_ vertices:[CGPoint])->Path {
        var path=Path()
        if let first=vertices.first {
            path.move(to:first)
            // addLines starts a new subpath at its first element; dropFirst
            // would discard the intended first corner of this polygon.
            for vertex in vertices.dropFirst() { path.addLine(to:vertex) }
            path.closeSubpath()
        }
        return path
    }
    private static func compose(_ a:Path,_ b:Path,_ operation:FaceBoolean)->Path {
        // Presentation only; exact membership and boundary policies are not inferred from CGPath.
        switch operation {
        case .intersection: Path(a.cgPath.intersection(b.cgPath))
        case .union: Path(a.cgPath.union(b.cgPath))
        case .difference: Path(a.cgPath.subtracting(b.cgPath))
        }
    }
    static func complexPicture(_ p: Projection, _ geometry: ComplexMagnitudeRegion.Geometry,
                               includesBoundary: Bool) -> Picture {
        var picture = Picture()
        func position(_ q: ComplexMagnitudeRegion.Point) -> CGPoint { p.point(q.re,q.im) }
        switch geometry {
        case .unsupported,.empty: break
        case .points(let points):
            picture.points = points.map(position)
        case .components(let components):
            for loop in components {
                let path = polygon(loop.map(position))
                picture.fill.addPath(path)
                if includesBoundary { picture.solidReferences.addPath(path) }
                else { picture.references.addPath(path) }
            }
        }
        return picture
    }

    static func formulaProjection(_ p:Projection,_ formula:RegionLabFormula?)->Picture {
        switch formula {
        case .none,.emptyReal: return Picture()
        case .realOrigin:
            return Picture(points:[p.point(0,0)])
        case .complexMagnitude(let region):
            return complexPicture(p, region.geometry(displayScale:max(p.scale,p.scaleY)),
                                  includesBoundary:region.relation == .lessOrEqual)
        case .epigraph: return projection(p,example:.epigraph,operation:.intersection)
        case .strip(let strip):
            var picture = Picture()
            guard !strip.isEmpty else { return picture }
            let lower=Double(strip.lower.numerator)/Double(strip.lower.denominator)
            let upper=Double(strip.upper.numerator)/Double(strip.upper.denominator)
            let (viewLo,viewHi) = strip.axis == .x ? (p.xmin,p.xmax) : (p.ymin,p.ymax)
            let lo=max(viewLo,lower),hi=min(viewHi,upper)
            guard lo <= hi else { return picture }
            if strip.order < 0, lo < hi {
                picture.fill = Path(strip.axis == .x ? p.rect(lo,p.ymin,hi,p.ymax) : p.rect(p.xmin,lo,p.xmax,hi))
            }
            func mark(_ coordinate: Double, _ boundary: Boundary) {
                guard viewLo <= coordinate && coordinate <= viewHi else { return }
                var path = Path()
                let (a,b) = strip.axis == .x
                    ? (p.point(coordinate,p.ymin),p.point(coordinate,p.ymax))
                    : (p.point(p.xmin,coordinate),p.point(p.xmax,coordinate))
                path.move(to:a); path.addLine(to:b)
                if boundary == .closed { picture.solidReferences.addPath(path) }
                else { picture.references.addPath(path) }
            }
            mark(lower,strip.lowerBoundary)
            if strip.order != 0 { mark(upper,strip.upperBoundary) }
            return picture
        case .oddPower(let curve, let reflected, let boundary):
            let viewport = SelfPowerEpigraph.Viewport(xmin:p.xmin,xmax:p.xmax,
                ymin:reflected ? -p.ymax : p.ymin,ymax:reflected ? -p.ymin : p.ymax)
            guard let plan = curve.plan(viewport,pixelWidth:Double(p.size.width),pixelHeight:Double(p.size.height))
            else { return Picture() }
            var picture = Picture()
            for loop in plan.components {
                picture.fill.addPath(polygon(loop.map { p.point($0.x,reflected ? -$0.y : $0.y) }))
            }
            for world in plan.strictBoundary {
                let points = world.map { p.point($0.x,reflected ? -$0.y : $0.y) }
                guard let first = points.first else { continue }
                var path = Path()
                path.move(to:first)
                for point in points.dropFirst() { path.addLine(to:point) }
                if boundary == .closed { picture.solidReferences.addPath(path) }
                else { picture.references.addPath(path) }
            }
            if boundary == .closed {
                picture.points = plan.contacts.map { p.point($0.x,reflected ? -$0.y : $0.y) }
            }
            return picture
        case .diskOnly(let d):
            let radius=sqrt(Double(d.radiusSquared.numerator)/Double(d.radiusSquared.denominator))
            let circle=Path(ellipseIn:p.rect(-radius,-radius,radius,radius))
            return Picture(fill:circle,references:circle,dashed:d.boundary == .open)
        case .halfPlaneOnly(let wall):
            func val(_ e:ExactNumber)->Double { Double(e.numerator)/Double(e.denominator) }
            let a=val(wall.a),b=val(wall.b),c=val(wall.c)
            let vertices=[(p.xmin,p.ymin),(p.xmax,p.ymin),(p.xmax,p.ymax),(p.xmin,p.ymax)]
            func side(_ v:(Double,Double))->Double { a*v.0+b*v.1-c }
            var inside:[CGPoint]=[],cuts:[CGPoint]=[]
            for i in vertices.indices {
                let v=vertices[i],w=vertices[(i+1)%4],l=side(v),r=side(w)
                if l<=0 { inside.append(p.point(v.0,v.1)) }
                if l==0 { cuts.append(p.point(v.0,v.1)) }
                if (l<0 && r>0) || (l>0 && r<0) {
                    let t=l/(l-r),q=p.point(v.0+t*(w.0-v.0),v.1+t*(w.1-v.1))
                    inside.append(q);cuts.append(q)
                }
            }
            var line=Path()
            if let a=cuts.first,let b=cuts.last { line.move(to:a);line.addLine(to:b) }
            return Picture(fill:polygon(inside),references:line,dashed:wall.boundary == .open)
        case let .diskLine(d,w,clip):
            func val(_ v:ExactNumber)->Double { Double(v.numerator)/Double(v.denominator) }
            let radius=sqrt(val(d.radiusSquared))
            let cx=val(d.centerX),cy=val(d.centerY)
            let circle=Path(ellipseIn:p.rect(cx-radius,cy-radius,cx+radius,cy+radius))
            let a=val(w.a),b=val(w.b),c=val(w.c)
            let corners=[(p.xmin,p.ymin),(p.xmax,p.ymin),(p.xmax,p.ymax),(p.xmin,p.ymax)]
            func s(_ v:(Double,Double))->Double { a*v.0+b*v.1-c }
            var cuts:[CGPoint]=[]
            for i in corners.indices {
                let v=corners[i],n=corners[(i+1)%4]; let lhs=s(v),rhs=s(n)
                if lhs==0 { cuts.append(p.point(v.0,v.1)) }
                if (lhs<0 && rhs>0) || (lhs>0 && rhs<0) {
                    let t=lhs/(lhs-rhs), q=p.point(v.0+t*(n.0-v.0),v.1+t*(n.1-v.1))
                    cuts.append(q)
                }
            }
            var wall=Path(), result=Picture(dashed: true)
            if let first=cuts.first,let last=cuts.last,first != last { wall.move(to:first);wall.addLine(to:last) }
            if d.boundary == .closed { result.solidReferences.addPath(circle) }
            else { result.references.addPath(circle) }
            if w.boundary == .closed { result.solidReferences.addPath(wall) }
            else { result.references.addPath(wall) }
            switch clip {
            case .empty: break
            case let .point(q): result.points=[p.point(val(q.x),val(q.y))]
            case .full,.fullExcept: result.fill=circle
            case .arcChord:
                // Sample the already classified arc for display; on a half-circle,
                // intersecting the ellipse and a viewport path can drop a side at
                // contact with the ellipse's cubic-segment joins.
                let axis=atan2(b,a)+Double.pi
                let centeredThreshold = c - a*cx - b*cy
                let half=acos(min(1,max(-1,-centeredThreshold/(radius*hypot(a,b)))))
                let effort = ceil(radius*max(p.scale,p.scaleY)*half/3)
                let n = Int(min(512,max(24,effort)))
                result.fill=polygon((0...n).map { i in
                    let phi=axis-half+(2*half*Double(i)/Double(n))
                    return p.point(cx+radius*cos(phi),cy+radius*sin(phi))
                })
            case .unknown,.unsupported: break
            }
            return result
        }
    }
    private static func epigraphRow(_ p:Projection,_ band:SelfPowerEpigraph.Strip)->[CGPoint] {
        func lower(_ x:Double)->CGPoint {
            let y=min(p.ymax,max(p.ymin,x==0 ? 1 : exp(x*log(x))))
            return p.point(x,y)
        }
        let left=lower(band.lo),right=lower(band.hi)
        if band.lower == .includedViewportBottom { return [left,right] }
        var row=[left], splits=0
        func subdivide(_ a:Double,_ b:Double,_ pa:CGPoint,_ pb:CGPoint,_ depth:Int) {
            let mid=a+(b-a)/2, pm=lower(mid)
            let error=abs(pm.y-(pa.y+pb.y)/2)
            // x^x is convex on x>0. On an unclipped branch its maximum
            // chord gap is no more than twice the gap at the midpoint.
            if depth<16,splits<2048,mid>a,mid<b,(error>0.11 || abs(pa.x-pb.x)>24) {
                splits+=1
                subdivide(a,mid,pa,pm,depth+1)
                subdivide(mid,b,pm,pb,depth+1)
            } else { row.append(pb) }
        }
        subdivide(band.lo,band.hi,left,right,0)
        return row
    }
    static func projection(_ p:Projection,example:Example,operation:FaceBoolean,radius:Double=1,slope:Double=0,offset:Double=0,closed:Bool=false)->Picture {
        var view=Picture(dashed:!closed || example == .epigraph)
        switch example {
        case .diskLine:
            let b:Boundary=closed ? .closed:.open
            let request=ParameterizedDiskLine(centerX:.fixed(exact(0)),centerY:.fixed(exact(0)),radius:.variable("r"),lineA:.fixed(exact(1)),lineB:.variable("m"),threshold:.variable("a"),diskBoundary:b,wallBoundary:b)
            guard case let .ready(clip,_) = request.evaluate(["r":exact(Int64(radius*4),4),"m":exact(Int64(slope*4),4),"a":exact(Int64(offset*4),4)]) else { return view }
            let a=Path(ellipseIn:p.rect(-radius,-radius,radius,radius))
            let viewport=[(p.xmin,p.ymin),(p.xmax,p.ymin),(p.xmax,p.ymax),(p.xmin,p.ymax)]
            func s(_ v:(Double,Double))->Double { v.0+slope*v.1-offset }
            var shape:[CGPoint]=[],crosses:[CGPoint]=[]
            for i in viewport.indices {
                let v=viewport[i],w=viewport[(i+1)%4]; let sv=s(v),sw=s(w)
                if sv<=0 { shape.append(p.point(v.0,v.1)) }
                if (sv<0 && sw>0) || (sv>0 && sw<0) || (sv == 0 && sw != 0) {
                    let t=sv/(sv-sw);let cross=p.point(v.0+t*(w.0-v.0),v.1+t*(w.1-v.1))
                    if sv != 0 { shape.append(cross) }; crosses.append(cross)
                }
            }
            view.references=a
            if let first=crosses.first,let last=crosses.last { view.references.move(to:first);view.references.addLine(to:last) }
            if operation == .intersection {
                switch clip {
                case .empty: break
                case .point(let q): view.points=[p.point(Double(q.x.numerator)/Double(q.x.denominator),Double(q.y.numerator)/Double(q.y.denominator))]
                case .full,.fullExcept: view.fill=a
                default: view.fill=compose(a,polygon(shape),operation)
                }
            } else { view.fill=compose(a,polygon(shape),operation) }
        case .disks:
            guard let split=OffsetDiskSplit(.init(x:-1,y:0,r:2,closed:closed),.init(x:1,y:0,r:2,closed:closed)) else { return view }
            let a=Path(ellipseIn:p.rect(-3,-2,1,2)),b=Path(ellipseIn:p.rect(-1,-2,3,2))
            if !split.selectedInteriorFaces(operation).isEmpty { view.fill=compose(a,b,operation) }
            view.references=a;view.references.addPath(b)
        case .rects:
            let f=Array(repeating:closed,count:4)
            let a=LabSet.rect(.init(-3,-3,3,3,f)),b=LabSet.rect(.init(-1,-1,1,1,f))
            let op:LabSet = switch operation { case .intersection:.intersection(a,b);case .union:.union(a,b);case .difference:.difference(a,b) }
            guard let c=RectilinearArrangement(op) else { return view }
            for j in 0..<(c.boundsY.count-1) { for i in 0..<(c.boundsX.count-1) {
                if c.accepted[(2*j+1)*c.width+2*i+1] {
                    view.fill.addRect(p.rect(Double(c.boundsX[i]),Double(c.boundsY[j]),Double(c.boundsX[i+1]),Double(c.boundsY[j+1])))
                }
            }}
            view.references.addRect(p.rect(-3,-3,3,3));view.references.addRect(p.rect(-1,-1,1,1))
        case .radial:
            let a:[Int64]=[2,8,4,7,2,9,2,5],b:[Int64]=[7,3,6,2,8,1,7,3]
            guard let c=RadialCurveArrangement(a:a,b:b,closedA:closed,closedB:closed) else { return view }
            func shape(_ r:[Int64])->Path {
                let n=r.count
                var pts:[CGPoint]=[]
                for i in 0..<n {
                    var marks=(0..<32).map { Double($0)/32 }
                    if let root=c.sectors[i].crossing { marks.append(Double(root.num)/Double(root.den)) }
                    for t in marks.sorted() {
                        let rho=sqrt((1-t)*Double(r[i])+t*Double(r[(i+1)%n]))
                        let phi=(Double(i)+t)*2*Double.pi/Double(n)
                        pts.append(p.point(rho*cos(phi),rho*sin(phi)))
                    }
                }
                return polygon(pts)
            }
            let aa=shape(a),bb=shape(b)
            view.fill=compose(aa,bb,operation);view.references=aa;view.references.addPath(bb)
        case .epigraph:
            guard let cut=SelfPowerEpigraph.plan(.init(xmin:p.xmin,xmax:p.xmax,ymin:p.ymin,ymax:p.ymax)) else { return view }
            var run:[CGPoint]=[]
            var traceEnd:CGPoint?
            var lastX:Double?
            func flush() {
                if let first=run.first,let last=run.last {
                    let top=p.point(0,p.ymax).y
                    view.fill.addPath(polygon(run+[CGPoint(x:last.x,y:top),CGPoint(x:first.x,y:top)]))
                }
                run.removeAll(keepingCapacity:true)
                traceEnd=nil
                lastX=nil
            }
            // The turning point and bottom-boundary cuts divide the analysis,
            // not the painted surface. Contiguous bands share a single contour.
            for band in cut.strips {
                guard band.lower != .none else { flush();continue }
                if let lastX,lastX != band.lo { flush() }
                let row=epigraphRow(p,band)
                if run.isEmpty { run=row }
                else { run.append(contentsOf:row.dropFirst()) }
                lastX=band.hi
                if band.lower == .strictCurve,let begin=row.first {
                    if traceEnd != begin { view.references.move(to:begin) }
                    for point in row.dropFirst() { view.references.addLine(to:point) }
                    traceEnd=row.last
                } else { traceEnd=nil }
            }
            flush()
            if cut.domainStartsOpen && p.ymax>1 {
                view.references.move(to:p.point(0,max(1,p.ymin)));view.references.addLine(to:p.point(0,p.ymax))
            }
        case .integral,.input: break
        }
        return view
    }
}
@available(macOS 14.0, *)
package struct PlaneWorkspaceRegionOverlay: View {
    let layers:[(PlaneWorkspaceRegion,Color)]
    let x:ClosedRange<Double>,y:ClosedRange<Double>
    package init(layers:[(PlaneWorkspaceRegion,Color)],x:ClosedRange<Double>,y:ClosedRange<Double>) {
        self.layers=layers;self.x=x;self.y=y
    }
    package static func draw(
        _ region: PlaneWorkspaceRegion, tint: Color, context: GraphicsContext,
        size: CGSize, x: ClosedRange<Double>, y: ClosedRange<Double>
    ) {
        draw(region, tint: tint, context: context,
             projection: PlaneRegionTestView.Projection(size: size, x: x, y: y))
    }

    private static func draw(
        _ region: PlaneWorkspaceRegion, tint: Color, context: GraphicsContext,
        projection: PlaneRegionTestView.Projection
    ) {
        let picture = PlaneRegionTestView.formulaProjection(projection, region.drawing)
        context.fill(picture.fill, with: .color(tint.opacity(0.22)))
        context.stroke(picture.references, with: .color(tint),
                       style: .init(lineWidth: 1, dash: picture.dashed ? [5,4] : []))
        context.stroke(picture.solidReferences, with: .color(tint), lineWidth: 1)
        for point in picture.points {
            context.fill(Path(ellipseIn: CGRect(x: point.x-3, y: point.y-3, width: 6, height: 6)),
                         with: .color(tint))
        }
    }

    package var body: some View {
        Canvas { context,size in
            let p=PlaneRegionTestView.Projection(size:size,x:x,y:y)
            for (region,color) in layers {
                Self.draw(region, tint: color, context: context, projection: p)
            }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// Separate domain presentation: real curves never appear against Re/Im axes.
@available(macOS 14.0, *)
package struct PlaneWorkspaceComplexRegionOverlay: View {
    let layers: [(PlaneWorkspaceRegion,Color)]
    let x: ClosedRange<Double>, y: ClosedRange<Double>
    let background: Color
    let foreground: Color

    package init(layers: [(PlaneWorkspaceRegion,Color)], x: ClosedRange<Double>, y: ClosedRange<Double>,
                 background: Color, foreground: Color) {
        self.layers = layers
        self.x = x
        self.y = y
        self.background = background
        self.foreground = foreground
    }

    package var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = min(size.width/(x.upperBound-x.lowerBound),size.height/(y.upperBound-y.lowerBound))
            if scale.isFinite, scale > 0 {
                let cx = (x.lowerBound+x.upperBound)/2, cy = (y.lowerBound+y.upperBound)/2
                let w = size.width/(2*scale), h = size.height/(2*scale)
                let p = PlaneRegionTestView.Projection(size:size,x:(cx-w)...(cx+w),y:(cy-h)...(cy+h))
                let plans = layers.compactMap { region,color -> (ComplexMagnitudeRegion.Geometry,Bool,Color)? in
                    guard case .complexMagnitude(let model) = region.drawing else { return nil }
                    return (model.geometry(displayScale:scale),model.relation == .lessOrEqual,color)
                }
                Canvas { context,size in
                    let origin = p.point(0,0)
                    var axes = Path()
                    axes.move(to:.init(x:0,y:origin.y)); axes.addLine(to:.init(x:size.width,y:origin.y))
                    axes.move(to:.init(x:origin.x,y:0)); axes.addLine(to:.init(x:origin.x,y:size.height))
                    context.stroke(axes,with:.color(foreground.opacity(0.4)))
                    context.draw(Text("Re").font(.caption).foregroundColor(foreground),
                                 at:.init(x:size.width-20,y:min(size.height-12,max(12,origin.y-12))))
                    context.draw(Text("Im").font(.caption).foregroundColor(foreground),
                                 at:.init(x:min(size.width-15,max(15,origin.x+15)),y:12))
                    for (plan,boundary,color) in plans {
                        let picture = PlaneRegionTestView.complexPicture(p,plan,includesBoundary:boundary)
                        context.fill(picture.fill,with:.color(color.opacity(0.22)))
                        context.stroke(picture.references,with:.color(color),style:.init(lineWidth:1.3,dash:[5,4]))
                        context.stroke(picture.solidReferences,with:.color(color),lineWidth:1.3)
                        for q in picture.points {
                            context.fill(Path(ellipseIn:.init(x:q.x-3,y:q.y-3,width:6,height:6)),with:.color(color))
                        }
                    }
                }
                .overlay(alignment:.bottomLeading) {
                    if plans.contains(where:{ if case .unsupported = $0.0 { return true }; return false }) {
                        Text("部分复模边界超过当前绘制精度，请缩小视图。")
                            .font(.caption).foregroundStyle(foreground).padding(8)
                    } else if !plans.isEmpty && plans.allSatisfy({ if case .empty = $0.0 { return true }; return false }) {
                        Text("空集 ∅").font(.caption).foregroundStyle(foreground).padding(8)
                    }
                }
            }
        }
        .background(background)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityLabel("复平面，实轴 Re，虚轴 Im")
    }
}
#endif
