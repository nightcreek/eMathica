import Foundation
import MathSemantics

// Intentionally narrow test input. No rewriting or fallback to canned plots.
enum RegionLabFormula: Sendable {
    case diskOnly(Disk2D), halfPlaneOnly(HalfPlane2D)
    case diskLine(Disk2D, HalfPlane2D, DiskClipResult)
    case complexMagnitude(ComplexMagnitudeRegion)
    case epigraph
    case emptyReal, realOrigin
    case strip(PlaneAxisStrip)
    case oddPower(OddPowerSubgraph, reflected: Bool, boundary: Boundary)

    enum InputFailure: Error, Equatable {
        case unsupported, invalidNumber, degenerateLine, unrepresentable
        var message:String {
            switch self {
            case .unsupported: "目前只支持圆盘与线性半平面，或 y>x^x 与 x>0。"
            case .invalidNumber: "请输入有界整数、小数或分数；圆的半径平方必须为正，分母不能为零。"
            case .degenerateLine: "半平面的 x、y 系数不能同时为零。"
            case .unrepresentable: "当前精确计算无法表示这个组合；没有绘制结果。"
            }
        }
    }
    private enum ScalarSign: String { case less="<", lessEqual="<=", greater=">", greaterEqual=">=" }
    private struct Comparison {
        let lhs:String,rhs:String, sign:ScalarSign
        var boundary:Boundary { sign == .lessEqual || sign == .greaterEqual ? .closed:.open }
        var isGreater:Bool { sign == .greater || sign == .greaterEqual }
    }
    private static func normalized(_ s:String)->String {
        s.replacingOccurrences(of:"²",with:"^2").replacingOccurrences(of:"≤",with:"<=")
            .replacingOccurrences(of:"≥",with:">=").replacingOccurrences(of:"−",with:"-")
            .filter { !$0.isWhitespace }
    }
    private static func comparison(_ s:String)->Comparison? {
        guard let index=s.firstIndex(where:{ $0=="<" || $0==">" }) else { return nil }
        var end=s.index(after:index)
        if end<s.endIndex && s[end]=="=" { end=s.index(after:end) }
        let lhs=String(s[..<index]),rhs=String(s[end...])
        guard !lhs.isEmpty,!rhs.isEmpty,!rhs.contains(where:{"<>=∩∪".contains($0)}),
              let sign=ScalarSign(rawValue:String(s[index..<end])) else { return nil }
        return Comparison(lhs:lhs,rhs:rhs,sign:sign)
    }
    private static func number(_ token:String,allowUnit:Bool=false) throws -> ExactNumber {
        let value=token.hasSuffix("*") && allowUnit ? String(token.dropLast()) : token
        if allowUnit && (value.isEmpty || value=="+" || value=="-") {
            return try ExactNumber(numerator:value=="-" ? -1:1)
        }
        guard value.range(of:#"^[+-]?(?:\d+(?:/\d+|\.\d{1,3})?|\.\d{1,3})$"#,options:.regularExpression) != nil
        else { throw InputFailure.invalidNumber }
        let neg=value.hasPrefix("-"), unsigned=String(value.dropFirst(value.hasPrefix("+") || neg ? 1:0))
        let parts=unsigned.split(separator:"/",omittingEmptySubsequences:false)
        let n:Int64,d:Int64
        if parts.count==2 {
            guard let a=Int64(parts[0]),let b=Int64(parts[1]),a>=0,(1...1000).contains(b) else { throw InputFailure.invalidNumber }
            n=a;d=b
        } else if parts.count==1, unsigned.contains(".") {
            let decimals=unsigned.split(separator:".",omittingEmptySubsequences:false)
            guard decimals.count==2,(1...3).contains(decimals[1].count),
                  let a=Int64(decimals[0].isEmpty ? "0":String(decimals[0])),(0...1000).contains(a),
                  let b=Int64(decimals[1]),b>=0 else { throw InputFailure.invalidNumber }
            d=[1,10,100,1000][decimals[1].count];n=a*d+b
        } else {
            guard let a=Int64(unsigned),a>=0 else { throw InputFailure.invalidNumber }
            n=a;d=1
        }
        guard n<=1000*d else { throw InputFailure.invalidNumber }
        return try ExactNumber(numerator:neg ? -n:n,denominator:d)
    }
    private static func normal(_ lhs:String) throws -> (ExactNumber,ExactNumber) {
        // Parse affine homogeneous ax+by on one side; the finite scalar belongs on the other.
        let atom=#"(?:\d+(?:/\d+|\.\d{1,3})?|\.\d{1,3})"#
        let pattern = #"^[+-]?(?:(?:\#(atom))\*?)?[xy](?:[+-](?:(?:\#(atom))\*?)?[xy])?$"#
        guard lhs.range(of:pattern,options:.regularExpression) != nil else { throw InputFailure.unsupported }
        var x:ExactNumber?,y:ExactNumber?,start=lhs.startIndex
        for i in lhs.indices where lhs[i]=="x" || lhs[i]=="y" {
            let n=try number(String(lhs[start..<i]),allowUnit:true)
            if lhs[i]=="x" { guard x==nil else { throw InputFailure.unsupported }; x=n }
            else { guard y==nil else { throw InputFailure.unsupported }; y=n }
            start=lhs.index(after:i)
        }
        let zero=try ExactNumber(numerator:0)
        return (x ?? zero,y ?? zero)
    }
    static func parseHalfPlane(_ source: String, space: CoordinateSpace) throws -> HalfPlane2D {
        guard source.utf8.count <= 128 else { throw InputFailure.unsupported }
        guard source.range(of:#"\d\s+\d"#, options:.regularExpression) == nil else {
            throw InputFailure.invalidNumber
        }
        guard let value = comparison(normalized(source)) else { throw InputFailure.unsupported }
        return try halfPlane(value, space: space)
    }

    private static func halfPlane(_ comparison: Comparison, space: CoordinateSpace) throws -> HalfPlane2D {
        let (a,b) = try normal(comparison.lhs)
        let c = try number(comparison.rhs)
        guard a.numerator != 0 || b.numerator != 0 else { throw InputFailure.degenerateLine }
        func oriented(_ number: ExactNumber) throws -> ExactNumber {
            comparison.isGreater ? try ExactNumber(numerator: -number.numerator, denominator: number.denominator) : number
        }
        return HalfPlane2D(a: try oriented(a), b: try oriented(b), c: try oriented(c),
                           boundary: comparison.boundary, space: space, source: "formula.wall")
    }

    static func parse(_ first:String,_ second:String) throws -> RegionLabFormula {
        guard first.utf8.count<=128,second.utf8.count<=128 else { throw InputFailure.unsupported }
        guard [first,second].allSatisfy({ $0.range(of:#"\d\s+\d"#,options:.regularExpression)==nil })
        else { throw InputFailure.invalidNumber }
        let a=normalized(first),b=normalized(second)
        if (a=="y>x^x" && b=="x>0") || (b=="y>x^x" && a=="x>0") { return .epigraph }
        guard let aa=comparison(a),let bb=comparison(b) else { throw InputFailure.unsupported }
        let diskSpellings=["x^2+y^2","y^2+x^2"]
        let diskC:Comparison,wallC:Comparison
        if diskSpellings.contains(aa.lhs) { diskC=aa;wallC=bb }
        else if diskSpellings.contains(bb.lhs) { diskC=bb;wallC=aa }
        else { throw InputFailure.unsupported }
        guard !diskC.isGreater else { throw InputFailure.unsupported }
        let r2=try number(diskC.rhs)
        guard r2.numerator>0 else { throw InputFailure.invalidNumber }
        let zero=try ExactNumber(numerator:0),space=CoordinateSpace.math("plane")
        let disk=Disk2D(centerX:zero,centerY:zero,radiusSquared:r2,boundary:diskC.boundary,space:space,source:"formula.disk")
        let wall = try halfPlane(wallC, space: space)
        let clip=Region2D.intersection(.disk(disk),.halfPlane(wall)).analyticDiskClip()
        guard clip != .unknown,clip != .unsupported else { throw InputFailure.unrepresentable }
        return .diskLine(disk,wall,clip)
    }
}
