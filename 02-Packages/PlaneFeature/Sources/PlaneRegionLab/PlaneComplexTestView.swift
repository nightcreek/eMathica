#if os(macOS)
import SwiftUI

@available(macOS 14.0, *)
public struct PlaneComplexTestView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var function = ComplexMagnitudeRegion.Function.identity
    @State private var threshold = "1"
    @State private var includesBoundary = false
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero

    public init() {}

    public var body: some View {
        let q = Double(threshold.trimmingCharacters(in:.whitespacesAndNewlines))
        let model = q.map { ComplexMagnitudeRegion(function:function,q:$0,relation:includesBoundary ? .lessOrEqual : .less) }
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("复平面 · 按模填色").font(.headline)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                Picker("复值式",selection:$function) {
                    ForEach(ComplexMagnitudeRegion.Function.allCases) { Text($0.expression).tag($0) }
                }
                Text(includesBoundary ? "≤" : "<")
                TextField("阈值 q",text:$threshold).frame(width:90)
                    .accessibilityIdentifier("complex-threshold")
                Toggle("含边界",isOn:$includesBoundary)
            }
            .onChange(of:function) { _, next in threshold = next.defaultThreshold; zoom = 1; offset = .zero }
            HStack {
                Text("缩放")
                Slider(value:$zoom,in:0.5...6)
                Button("重置视口") { zoom = 1; offset = .zero }
            }
            Text(caption(model)).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("complex-status")
            GeometryReader { geometry in
                let bound = function == .identity ? max(1.6,abs(q ?? 1)*1.25) : 1.6
                let scale = Double(min(geometry.size.width,geometry.size.height)) / (2*min(24,bound)) * zoom
                let plan = model?.geometry(displayScale:scale) ?? .unsupported
                Canvas { context,size in
                    let origin = CGPoint(x:size.width/2+offset.width+drag.width,y:size.height/2+offset.height+drag.height)
                    func position(_ p:ComplexMagnitudeRegion.Point) -> CGPoint {
                        CGPoint(x:origin.x+p.re*scale,y:origin.y-p.im*scale)
                    }
                    var axes = Path()
                    axes.move(to:.init(x:0,y:origin.y)); axes.addLine(to:.init(x:size.width,y:origin.y))
                    axes.move(to:.init(x:origin.x,y:0)); axes.addLine(to:.init(x:origin.x,y:size.height))
                    context.stroke(axes,with:.color(.secondary.opacity(0.5)))
                    context.draw(Text("Re").font(.caption),at:.init(x:size.width-18,y:min(size.height-12,max(12,origin.y-12))))
                    context.draw(Text("Im").font(.caption),at:.init(x:min(size.width-14,max(14,origin.x+15)),y:12))
                    switch plan {
                    case .components(let loops):
                        for loop in loops {
                            guard let first=loop.first else { continue }
                            var path=Path();path.move(to:position(first))
                            for point in loop.dropFirst() { path.addLine(to:position(point)) }
                            path.closeSubpath()
                            context.fill(path,with:.color(.blue.opacity(0.24)))
                            context.stroke(path,with:.color(.blue),style:.init(lineWidth:1.3,dash:includesBoundary ? [] : [5,4]))
                        }
                    case .points(let points):
                        for p in points {
                            let c=position(p)
                            context.fill(Path(ellipseIn:.init(x:c.x-3,y:c.y-3,width:6,height:6)),with:.color(.blue))
                        }
                    case .empty,.unsupported: break
                    }
                }
                .overlay(alignment:.bottomLeading) {
                    if case .unsupported=plan, model?.isSupported == true {
                        Text("当前缩放下边界过细，请缩小视图。").font(.caption).padding(8)
                    }
                }
                .accessibilityLabel("复平面，实轴 Re，虚轴 Im")
                .clipped()
                .contentShape(Rectangle())
                .gesture(DragGesture().updating($drag) { value,state,_ in state=value.translation }
                    .onEnded { value in offset.width += value.translation.width; offset.height += value.translation.height })
            }
            .frame(minHeight:390)
            .background(.background.secondary, in:RoundedRectangle(cornerRadius:8))
        }
        .padding(18)
        .frame(minWidth:640,minHeight:535)
    }

    private func caption(_ model: ComplexMagnitudeRegion?) -> String {
        guard let model, model.q.isFinite else { return "请输入有限的实数阈值 q。" }
        guard model.isSupported else {
            return function == .identity ? "此测试入口支持 q≤16。" : "双区域示例只覆盖 q<1；合并后的区域暂不支持。"
        }
        if model.q < 0 || (model.q == 0 && !includesBoundary) { return "空集：模不能小于零。" }
        if model.q == 0 { return "只显示模为零的点。" }
        return includesBoundary ? "实线：等于阈值的点也包含。" : "虚线：边界上的点不包含。"
    }
}
#endif
