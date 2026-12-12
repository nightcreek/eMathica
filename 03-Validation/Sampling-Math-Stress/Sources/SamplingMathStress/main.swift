import Foundation
import MathSemantics
import Sampling

private enum Kind: Sendable { case explicit, parametric, polar }
private struct Seed: Sendable {
    let id: String
    let formula: String
    let kind: Kind
    let domain: ClosedRange<Double>
    let x: @Sendable (Double) -> Double?
    let y: (@Sendable (Double) -> Double?)?
}

private func finite(_ value: Double) -> Double? { value.isFinite ? value : nil }
private func root(_ value: Double) -> Double? { value >= 0 ? finite(sqrt(value)) : nil }
private func quotient(_ numerator: Double, _ denominator: Double) -> Double? {
    guard denominator != 0 else { return nil }
    return finite(numerator / denominator)
}

private func seeds() -> [Seed] {
    let f: [(String, ClosedRange<Double>, @Sendable (Double) -> Double?)] = [
        ("F01", -3...3, { x in finite(exp(-x*x/8) * sin(x*x*x)) }),
        ("F02", -Double.pi...Double.pi, { x in finite(sin(x + 3*sin(5*x))) }),
        ("F03", -2...2, { x in finite(sin(exp(x)) * cos(x*x)) }),
        ("F04", -2...2, { x in quotient(sin(20*x), 1 + 100*pow(x*x-1, 2)) }),
        ("F05", -3...3, { x in quotient(sin(x*x), x*x-1) }),
        ("F06", -2...2, { x in finite(tan(x*x + sin(x))) }),
        ("F07", -3...3, { x in finite(sqrt(abs(sin(x*x))) * cos(3*x)) }),
        ("F08", -3...3, { x in root(cos(3*x) - sin(x*x)) }),
        ("F09", -3...3, { x in let v = abs(sin(x*x)+0.2); return v > 0 ? finite(log(v)) : nil }),
        ("F10", -0.5...0.5, { x in x == 0 ? nil : finite(x*x*sin(1/(x*x)) + sin(5*x)) }),
        ("F11", 0...1, { x in finite(exp(-1000*pow(x-0.371, 2)) + sin(x)) }),
        ("F12", -Double.pi...Double.pi, { x in finite(sin(x) + 0.01*sin(1000*x)) }),
        ("F13", 0...4, { x in finite(atan(1000*sin(x*x))) }),
        ("F14", -Double.pi...Double.pi, { x in quotient(sin(30*x), cos(17*x)+1.01) }),
        ("F15", -1...1, { x in (0...8).reduce(0) { $0 + cos(pow(3, Double($1))*x)/pow(2, Double($1)) }.isFinite ? (0...8).reduce(0) { $0 + cos(pow(3, Double($1))*x)/pow(2, Double($1)) } : nil }),
    ]
    var result = f.map { Seed(id: $0.0, formula: formula(for: $0.0), kind: .explicit, domain: $0.1, x: $0.2, y: nil) }
    let p: [(String, ClosedRange<Double>, @Sendable (Double) -> Double?, @Sendable (Double) -> Double?)] = [
        ("P01", -2...2, { t in finite(cos(t*t*t)) }, { t in finite(sin(t*t*t)) }),
        ("P02", -Double.pi...Double.pi, { t in finite(sin(3*t+sin(7*t))) }, { t in finite(cos(5*t)) }),
        ("P03", 0...(2*Double.pi), { t in finite(cos(t)+0.3*cos(17*t)) }, { t in finite(sin(t)+0.3*sin(17*t)) }),
        ("P04", -4*Double.pi...(4*Double.pi), { t in finite(t-sin(t)) }, { t in finite(1-cos(t)) }),
        ("P05", -2...2, { t in finite(t*cos(t*t)) }, { t in finite(t*sin(t*t)) }),
        ("P06", -20...20, { t in quotient(sin(t), t) }, { t in quotient(1-cos(t), t) }),
        ("P07", -2...2, { t in finite(sin(t*t)) }, { t in finite(sin(t*t*t)) }),
        ("P08", 0...(2*Double.pi), { t in finite(pow(cos(t), 3)+0.05*cos(23*t)) }, { t in finite(pow(sin(t), 3)+0.05*sin(23*t)) }),
    ]
    result += p.map { Seed(id: $0.0, formula: formula(for: $0.0), kind: .parametric, domain: $0.1, x: $0.2, y: $0.3) }
    let r: [(String, ClosedRange<Double>, @Sendable (Double) -> Double?)] = [
        ("R01", 0...(2*Double.pi), { t in finite(sin(5*t)+0.4*cos(17*t)) }),
        ("R02", 0...(2*Double.pi), { t in finite(exp(cos(t))-2*cos(4*t)+pow(sin(t/12), 5)) }),
        ("R03", 0...(8*Double.pi), { t in finite(t*sin(t*t)) }),
        ("R04", 0...(4*Double.pi), { t in quotient(sin(7*t), 0.05+pow(cos(3*t), 2)) }),
        ("R05", 0...(2*Double.pi), { t in root(cos(5*t)+0.3*sin(13*t)) }),
        ("R06", 0...(2*Double.pi), { t in finite(1+0.3*sin(7*t+5*sin(3*t))) }),
        ("R07", 0...(10*Double.pi), { t in finite(exp(-t/10)*sin(t*t)) }),
    ]
    result += r.map { seed in
        Seed(id: seed.0, formula: formula(for: seed.0), kind: .polar, domain: seed.1,
             x: { t in seed.2(t) }, y: nil)
    }
    return result
}

private func formula(for id: String) -> String {
    let formulas: [String: String] = [
        "F01":"exp(-x^2/8)*sin(x^3)", "F02":"sin(x+3*sin(5*x))", "F03":"sin(exp(x))*cos(x^2)",
        "F04":"sin(20*x)/(1+100*(x^2-1)^2)", "F05":"sin(x^2)/(x^2-1)", "F06":"tan(x^2+sin(x))",
        "F07":"sqrt(abs(sin(x^2)))*cos(3*x)", "F08":"sqrt(cos(3*x)-sin(x^2))", "F09":"ln(abs(sin(x^2)+0.2))",
        "F10":"x^2*sin(1/x^2)+sin(5*x)", "F11":"exp(-1000*(x-0.371)^2)+sin(x)", "F12":"sin(x)+0.01*sin(1000*x)",
        "F13":"atan(1000*sin(x^2))", "F14":"sin(30*x)/(cos(17*x)+1.01)", "F15":"sum(cos(3^k*x)/2^k,k=0...8)",
        "P01":"(cos(t^3),sin(t^3))", "P02":"(sin(3*t+sin(7*t)),cos(5*t))",
        "P03":"(cos(t)+0.3*cos(17*t),sin(t)+0.3*sin(17*t))", "P04":"(t-sin(t),1-cos(t))",
        "P05":"(t*cos(t^2),t*sin(t^2))", "P06":"(sin(t)/t,(1-cos(t))/t)",
        "P07":"(sin(t^2),sin(t^3))", "P08":"(cos(t)^3+0.05*cos(23*t),sin(t)^3+0.05*sin(23*t))",
        "R01":"r=sin(5*theta)+0.4*cos(17*theta)", "R02":"r=exp(cos(theta))-2*cos(4*theta)+sin(theta/12)^5",
        "R03":"r=theta*sin(theta^2)", "R04":"r=sin(7*theta)/(0.05+cos(3*theta)^2)",
        "R05":"r=sqrt(cos(5*theta)+0.3*sin(13*theta))", "R06":"r=1+0.3*sin(7*theta+5*sin(3*theta))",
        "R07":"r=exp(-theta/10)*sin(theta^2)",
    ]
    return formulas[id] ?? id
}

private struct Record: Codable {
    let id: String
    let formula: String
    let variant: String
    let frequencyScale: Double
    let phaseOffset: Double
    let amplitudeScale: Double
    let outputShift: Double
    let nonuniformRemap: Bool
    let viewportScale: Double
    let viewportCenterX: Double
    let viewportCenterY: Double
    let domainLower: Double
    let domainUpper: Double
    let viewportXLower: Double
    let viewportXUpper: Double
    let viewportYLower: Double
    let viewportYUpper: Double
    let pixelWidth: Double
    let pixelHeight: Double
    let quality: String
    let status: String
    let evaluations: Int
    let refinements: Int
    let durationMilliseconds: Double
    let segments: Int
    let points: Int
    let denseScreenError: Double?
    let primaryDenseScreenError: Double?
    let recoveryDenseScreenError: Double?
    let undefinedReferenceInsideChord: Bool
    let referencePointMismatch: Double?
    let budget: Int
    let effectiveEvaluationBudget: Int
    let effectiveSubdivisionBudget: Int
}

private struct FormulaParser {
    private var tokens: [String]
    private var position = 0
    private let variable: Symbol
    private init(_ source: String, variable: Symbol) {
        self.variable = variable
        let pattern = #"(?:\d+(?:\.\d+)?)|(?:[A-Za-z_][A-Za-z_0-9]*)|[()+\-*/^]"#
        tokens = (try? NSRegularExpression(pattern: pattern).matches(in: source, range: NSRange(source.startIndex..., in: source)))?.compactMap {
            Range($0.range, in: source).map { String(source[$0]) }
        } ?? []
    }

    static func parse(_ source: String, variable: Symbol) -> Expr? {
        var parser = FormulaParser(source, variable: variable)
        guard let result = parser.addition(), parser.position == parser.tokens.count else { return nil }
        return result
    }

    private mutating func addition() -> Expr? {
        guard var result = product() else { return nil }
        while position < tokens.count, tokens[position] == "+" || tokens[position] == "-" {
            let op = tokens[position]; position += 1
            guard let rhs = product() else { return nil }
            result = .binary(op == "+" ? .add : .subtract, result, rhs)
        }
        return result
    }

    private mutating func product() -> Expr? {
        guard var result = unary() else { return nil }
        while position < tokens.count, tokens[position] == "*" || tokens[position] == "/" {
            let op = tokens[position]; position += 1
            guard let rhs = unary() else { return nil }
            result = .binary(op == "*" ? .multiply : .divide, result, rhs)
        }
        return result
    }

    private mutating func power() -> Expr? {
        guard var result = primary() else { return nil }
        if position < tokens.count, tokens[position] == "^" {
            position += 1
            guard let rhs = unary() else { return nil }
            result = .binary(.power, result, rhs)
        }
        return result
    }

    private mutating func unary() -> Expr? {
        if position < tokens.count, tokens[position] == "-" {
            position += 1
            guard let value = unary() else { return nil }
            return .unary(.negate, value)
        }
        if position < tokens.count, tokens[position] == "+" { position += 1; return unary() }
        return power()
    }

    private mutating func primary() -> Expr? {
        guard position < tokens.count else { return nil }
        let token = tokens[position]
        position += 1
        if token == "(" {
            guard let value = addition(), position < tokens.count, tokens[position] == ")" else { return nil }
            position += 1
            return value
        }
        if let decimal = Self.exact(token) { return .number(decimal) }
        if token == "pi" || token == "theta" || token == "t" || token == "x" {
            if token == "pi" { return .pi }
            return .symbol(variable)
        }
        guard position < tokens.count, tokens[position] == "(" else { return nil }
        position += 1
        guard let argument = addition(), position < tokens.count, tokens[position] == ")" else { return nil }
        position += 1
        switch token {
        case "sin": return .sine(argument)
        case "cos": return .cosine(argument)
        case "tan": return .tangent(argument)
        case "exp": return .exponential(argument)
        case "sqrt": return .unary(.squareRoot, argument)
        case "abs": return .absoluteValue(argument)
        case "ln": return .naturalLogarithm(argument)
        case "atan": return .arctangent(argument)
        default: return nil
        }
    }

    private static func exact(_ token: String) -> ExactNumber? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let whole = Int64(parts[0]) else { return nil }
        guard parts.count == 2 else { return try? ExactNumber(numerator: whole) }
        let fraction = String(parts[1])
        guard let fractional = Int64(fraction) else { return nil }
        let denominator = Int64(pow(10, Double(fraction.count)))
        let signedFraction = whole < 0 ? -fractional : fractional
        let (numerator, overflow) = whole.multipliedReportingOverflow(by: denominator)
        guard !overflow else { return nil }
        let (combined, addOverflow) = numerator.addingReportingOverflow(signedFraction)
        guard !addOverflow else { return nil }
        return try? ExactNumber(numerator: combined, denominator: denominator)
    }
}

private func number(_ value: Double) -> Expr {
    let magnitude = (try? ExactNumber(decimalLexeme: String(abs(value)))) ?? (try! ExactNumber(numerator: 0))
    let expression = Expr.number(magnitude)
    return value < 0 ? .unary(.negate, expression) : expression
}

private func replace(_ expression: Expr, variable: Symbol, with replacement: Expr) -> Expr {
    switch expression {
    case .symbol(let symbol) where symbol == variable: replacement
    case .unary(let op, let value): .unary(op, replace(value, variable: variable, with: replacement))
    case .binary(let op, let lhs, let rhs): .binary(op, replace(lhs, variable: variable, with: replacement), replace(rhs, variable: variable, with: replacement))
    case .sine(let x): .sine(replace(x, variable: variable, with: replacement))
    case .cosine(let x): .cosine(replace(x, variable: variable, with: replacement))
    case .tangent(let x): .tangent(replace(x, variable: variable, with: replacement))
    case .exponential(let x): .exponential(replace(x, variable: variable, with: replacement))
    case .naturalLogarithm(let x): .naturalLogarithm(replace(x, variable: variable, with: replacement))
    case .absoluteValue(let x): .absoluteValue(replace(x, variable: variable, with: replacement))
    case .arctangent(let x): .arctangent(replace(x, variable: variable, with: replacement))
    case .number, .pi, .symbol: expression
    default: expression
    }
}

private func evaluate(_ expression: Expr, variable: Symbol, at x: Double) -> Double? {
    func pair(_ lhs: Expr, _ rhs: Expr, _ operation: (Double, Double) -> Double) -> Double? {
        guard let a = evaluate(lhs, variable: variable, at: x), let b = evaluate(rhs, variable: variable, at: x) else { return nil }
        return finite(operation(a,b))
    }
    switch expression {
    case .number(let value): return Double(value.numerator)/Double(value.denominator)
    case .pi: return .pi
    case .symbol(let symbol): return symbol == variable ? x : nil
    case .unary(.positive, let value): return evaluate(value, variable: variable, at: x)
    case .unary(.negate, let value): return evaluate(value, variable: variable, at: x).map(-)
    case .unary(.squareRoot, let value): return evaluate(value, variable: variable, at: x).flatMap(root)
    case .binary(.add, let a, let b): return pair(a,b,+)
    case .binary(.subtract, let a, let b): return pair(a,b,-)
    case .binary(.multiply, let a, let b): return pair(a,b,*)
    case .binary(.divide, let a, let b): return pair(a,b) { $1 == 0 ? .nan : $0/$1 }
    case .binary(.power, let a, let b): return pair(a,b,pow)
    case .sine(let v): return evaluate(v, variable: variable, at: x).map(sin)
    case .cosine(let v): return evaluate(v, variable: variable, at: x).map(cos)
    case .tangent(let v): return evaluate(v, variable: variable, at: x).flatMap { finite(tan($0)) }
    case .exponential(let v): return evaluate(v, variable: variable, at: x).flatMap { finite(exp($0)) }
    case .naturalLogarithm(let v): return evaluate(v, variable: variable, at: x).flatMap { $0 > 0 ? finite(log($0)) : nil }
    case .absoluteValue(let v): return evaluate(v, variable: variable, at: x).map(abs)
    case .arctangent(let v): return evaluate(v, variable: variable, at: x).map(atan)
    default: return nil
    }
}

private func makeRequest(_ seed: Seed, variable: Symbol, independent: Symbol, frequency: Double,
                         phase: Double, amplitude: Double, shift: Double, warp: Bool,
                         domain: SamplingDomain, viewport: SamplingViewport,
                         quality: SamplingQuality) throws -> CurveSamplingRequest {
    let prefix = seed.kind == .polar ? "r=" : ""
    let source = String(seed.formula.dropFirst(prefix.count))
    let argument: Expr = .binary(.add,
        .binary(.add, .binary(.multiply, number(frequency), .symbol(variable)), number(phase)),
        warp && seed.kind == .parametric ? .binary(.multiply, number(3.0/100), .sine(.binary(.multiply, number(2), .symbol(variable)))) : number(0))
    func transformed(_ formula: String) throws -> Expr {
        let parsed: Expr?
        if formula.hasPrefix("sum(") {
            parsed = (0...8).reduce(number(0)) { partial, k in
                let phase = Expr.binary(.multiply, .binary(.power, number(3), number(Double(k))), .symbol(variable))
                let term = Expr.binary(.divide, .cosine(phase), .binary(.power, number(2), number(Double(k))))
                return .binary(.add, partial, term)
            }
        } else {
            parsed = FormulaParser.parse(formula, variable: variable)
        }
        guard let parsed else { throw NSError(domain: "stress", code: 1) }
        let substituted = replace(parsed, variable: variable, with: argument)
        return .binary(.add, .binary(.multiply, number(amplitude), substituted), number(shift))
    }
    let definition: CurveSamplingDefinition
    switch seed.kind {
    case .explicit:
        definition = .explicit(try transformed(source))
    case .polar:
        definition = .polar(radius: try transformed(source))
    case .parametric:
        let tuple = String(source.dropFirst().dropLast())
        let components = splitTuple(tuple)
        guard components.count == 2 else { throw NSError(domain: "stress", code: 2) }
        definition = .parametric(x: try transformed(components[0]), y: try transformed(components[1]))
    }
    return try CurveSamplingRequest(
        sourceBasis: SamplingSourceBasis(sourceIdentity: UUID(), revision: 1),
        definition: definition, independentVariable: independent, domain: domain,
        domainCondition: nil, quality: quality,
        budget: SamplingBudget(maximumInitialSamples: 33, maximumSubdivisions: 1_000,
                                maximumEvaluations: 2_048, maximumSubdivisionDepth: 18),
        viewport: viewport
    )
}

private func splitTuple(_ source: String) -> [String] {
    var depth = 0
    for index in source.indices {
        switch source[index] { case "(": depth += 1; case ")": depth -= 1; case "," where depth == 0:
            return [String(source[..<index]), String(source[source.index(after: index)...])]
        default: break }
    }
    return []
}

private func run() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let output = URL(fileURLWithPath: arguments.first ?? "03-Validation/Sampling-Math-Stress/Results", isDirectory: true)
    let selectedIDs = Set(arguments.dropFirst())
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let (scope, xDecl) = try SymbolScope().addingDeclaration(named: "x")
    let x = try scope.symbol(for: xDecl)
    var records: [Record] = []
    var svgCases: [(Seed, String, Double, CurveSamplingResult, SamplingViewport, (Double) -> (Double, Double)?)] = []

    for seed in seeds() where selectedIDs.isEmpty || selectedIDs.contains(seed.id) {
        for (variant, frequency, phase, amplitude, shift, warp) in [
            ("base", 1.0, 0.0, 1.0, 0.0, false),
            ("phase", 1.07, 0.13, 1.1, 0.015, false),
            ("frequency", 1.31, -0.07, 0.85, -0.01, false),
            ("nonuniform", 1.0, 0.0, 1.0, 0.0, true),
        ] {
            for (viewportCenterX, viewportCenterY, viewportScale) in [(0.0, 0.0, 0.65), (0.35, -0.2, 1.0), (-0.45, 0.25, 1.8)] {
                let lower = seed.domain.lowerBound
                let upper = seed.domain.upperBound
                let domain = try SamplingDomain(lowerBound: lower, upperBound: upper)
                let xRange = try SamplingDomain(lowerBound: viewportCenterX-viewportScale*3, upperBound: viewportCenterX+viewportScale*3)
                let yRange = try SamplingDomain(lowerBound: viewportCenterY-viewportScale*3, upperBound: viewportCenterY+viewportScale*3)
                let viewport = try SamplingViewport(xRange: xRange, yRange: yRange, pixelWidth: 960, pixelHeight: 640)
                let request = try makeRequest(seed, variable: x, independent: x,
                                              frequency: frequency, phase: phase, amplitude: amplitude,
                                              shift: shift, warp: warp, domain: domain,
                                              viewport: viewport, quality: .standard)
                let capability = SamplingEvaluationCapability(revision: 1, method: "seed-interpreter-v1") { expression, binding, t in
                    guard binding == x, let value = evaluate(expression, variable: x, at: t), value.isFinite else {
                        return .undefined("outside real domain")
                    }
                    return .value(value)
                }
                let started = ProcessInfo.processInfo.systemUptime
                let result = SamplingEngine().sample(request, using: capability)
                let durationMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1_000
                let error = denseError(seed: seed, result: result, frequency: frequency, phase: phase,
                                       amplitude: amplitude, shift: shift, warp: warp, viewport: viewport)
                let primaryError = denseError(seed: seed, segments: result.segments, frequency: frequency,
                    phase: phase, amplitude: amplitude, shift: shift, warp: warp, viewport: viewport)
                let recoveryError = denseError(seed: seed, segments: result.recoverySegments, frequency: frequency,
                    phase: phase, amplitude: amplitude, shift: shift, warp: warp, viewport: viewport)
                let pointMismatch = maxPointMismatch(seed: seed, result: result, frequency: frequency,
                                                     phase: phase, amplitude: amplitude, shift: shift,
                                                     warp: warp)
                records.append(Record(id: seed.id, formula: seed.formula, variant: variant,
                                      frequencyScale: frequency, phaseOffset: phase,
                                      amplitudeScale: amplitude, outputShift: shift, nonuniformRemap: warp,
                                      viewportScale: viewportScale, viewportCenterX: viewportCenterX,
                                      viewportCenterY: viewportCenterY,
                                      domainLower: lower, domainUpper: upper,
                                      viewportXLower: xRange.lowerBound, viewportXUpper: xRange.upperBound,
                                      viewportYLower: yRange.lowerBound, viewportYUpper: yRange.upperBound,
                                      pixelWidth: viewport.pixelWidth, pixelHeight: viewport.pixelHeight,
                                      quality: "standard", status: String(describing: result.status), evaluations: result.evaluationCount,
                                      refinements: result.refinementCount, durationMilliseconds: durationMilliseconds,
                                      segments: result.candidateSegments.count,
                                      points: result.candidateSegments.reduce(0) { $0 + $1.samples.count },
                                      denseScreenError: error?.isFinite == true ? error : nil,
                                      primaryDenseScreenError: primaryError?.isFinite == true ? primaryError : nil,
                                      recoveryDenseScreenError: recoveryError?.isFinite == true ? recoveryError : nil,
                                      undefinedReferenceInsideChord: error?.isInfinite == true,
                                      referencePointMismatch: pointMismatch,
                                      budget: request.budget.maximumEvaluations,
                                      effectiveEvaluationBudget: result.effectiveBudget.maximumEvaluations,
                                      effectiveSubdivisionBudget: result.effectiveBudget.maximumSubdivisions))
                if svgCases.count < 6 || ((error ?? 0) > 2 && svgCases.count < 20) {
                    svgCases.append((seed, variant, viewportScale, result, viewport, { t in
                        let u = t * frequency + phase + (warp && seed.kind == .parametric ? 0.03*sin(2*t) : 0)
                        guard let first = seed.x(u) else { return nil }
                        if seed.kind == .explicit { return (t, first * amplitude + shift) }
                        if seed.kind == .parametric, let second = seed.y?(u) { return (first * amplitude + shift, second * amplitude + shift) }
                        let radius = first*amplitude+shift
                        return (radius*cos(t), radius*sin(t))
                    }))
                }
            }
        }
    }

    let json = try JSONEncoder().encode(records)
    try json.write(to: output.appendingPathComponent("results.json"), options: .atomic)
    for (index, item) in svgCases.enumerated() {
        let svg = renderSVG(id: item.0.id, result: item.3, viewport: item.4, map: item.5)
        try svg.write(to: output.appendingPathComponent(String(format: "%02d-%@-%@.svg", index+1, item.0.id, item.1)), atomically: true, encoding: .utf8)
    }
    let failed = records.filter { $0.status.contains("evaluationFailure") || $0.status.contains("unsupported") }
    print("cases=\(records.count) failed=\(failed.count) output=\(output.path)")
    for record in records where (record.denseScreenError ?? 0) > 2 {
        print("high-error \(record.id) \(record.variant) scale=\(record.viewportScale) Epx=\(record.denseScreenError!) status=\(record.status)")
    }
    for record in records where record.undefinedReferenceInsideChord {
        print("undefined-inside-chord \(record.id) \(record.variant) scale=\(record.viewportScale) status=\(record.status)")
    }
    for record in records where (record.referencePointMismatch ?? 0) > 1e-8 {
        print("reference-point-mismatch \(record.id) \(record.variant) scale=\(record.viewportScale) error=\(record.referencePointMismatch!)")
    }
}

private func maxPointMismatch(seed: Seed, result: CurveSamplingResult, frequency: Double, phase: Double,
                              amplitude: Double, shift: Double, warp: Bool) -> Double? {
    var maximum = 0.0
    var found = false
    for sample in result.candidateSegments.flatMap(\.samples) {
        guard let t = sample.parameter else { continue }
        let u = t*frequency+phase+(warp && seed.kind == .parametric ? 0.03*sin(2*t) : 0)
        guard let first = seed.x(u) else { continue }
        let expected: (Double,Double)
        switch seed.kind {
        case .explicit: expected = (t, first*amplitude+shift)
        case .parametric:
            guard let second = seed.y?(u) else { continue }
            expected = (first*amplitude+shift, second*amplitude+shift)
        case .polar:
            let radius = first*amplitude+shift
            expected = (radius*cos(t), radius*sin(t))
        }
        maximum = max(maximum, hypot(sample.x-expected.0, sample.y-expected.1)); found = true
    }
    return found ? maximum : nil
}

private func denseError(seed: Seed, result: CurveSamplingResult, frequency: Double, phase: Double,
                        amplitude: Double, shift: Double, warp: Bool, viewport: SamplingViewport) -> Double? {
    denseError(seed: seed, segments: result.candidateSegments, frequency: frequency, phase: phase,
               amplitude: amplitude, shift: shift, warp: warp, viewport: viewport)
}

private func denseError(seed: Seed, segments: [CurveSegment], frequency: Double, phase: Double,
                        amplitude: Double, shift: Double, warp: Bool, viewport: SamplingViewport) -> Double? {
    let sx = viewport.pixelWidth / (viewport.xRange.upperBound - viewport.xRange.lowerBound)
    let sy = viewport.pixelHeight / (viewport.yRange.upperBound - viewport.yRange.lowerBound)
    var maximum = 0.0
    var observed = false
    for segment in segments {
        for (a, b) in zip(segment.samples, segment.samples.dropFirst()) {
            guard let ta = a.parameter, let tb = b.parameter else { continue }
            for k in 1..<32 {
                let q = Double(k)/32
                let t = ta + (tb-ta)*q
                let u = t*frequency+phase+(warp && seed.kind == .parametric ? 0.03*sin(2*t) : 0)
                guard let first = seed.x(u) else { maximum = .infinity; observed = true; continue }
                let truth: (Double, Double)
                switch seed.kind {
                case .explicit: truth = (t, first*amplitude+shift)
                case .parametric:
                    guard let second = seed.y?(u) else { maximum = .infinity; observed = true; continue }
                    truth = (first*amplitude+shift, second*amplitude+shift)
                case .polar:
                    let radius = first*amplitude+shift
                    truth = (radius*cos(t), radius*sin(t))
                }
                let dx = (truth.0 - (a.x+(b.x-a.x)*q))*sx
                let dy = (truth.1 - (a.y+(b.y-a.y)*q))*sy
                maximum = max(maximum, hypot(dx, dy)); observed = true
            }
        }
    }
    return observed ? maximum : nil
}

private func renderSVG(id: String, result: CurveSamplingResult, viewport: SamplingViewport,
                       map: (Double) -> (Double, Double)?) -> String {
    func xy(_ x: Double, _ y: Double) -> (Double, Double) {
        ((x-viewport.xRange.lowerBound)/(viewport.xRange.upperBound-viewport.xRange.lowerBound)*960,
         (viewport.yRange.upperBound-y)/(viewport.yRange.upperBound-viewport.yRange.lowerBound)*640)
    }
    var paths = ""
    let lower = result.basis.request.domain.lowerBound
    let upper = result.basis.request.domain.upperBound
    var points: [(Double,Double)] = []
    for index in 0...2048 {
        let t = lower+(upper-lower)*Double(index)/2048
        guard let p = map(t) else {
            if points.count > 1 { paths += path(points, color: "#94a3b8", width: 1.5) }
            points = []; continue
        }
        points.append(xy(p.0,p.1))
    }
    if points.count > 1 { paths += path(points, color: "#94a3b8", width: 1.5) }
    for segment in result.candidateSegments {
        let line = segment.samples.map { xy($0.x,$0.y) }
        if line.count > 1 { paths += path(line, color: "#2563eb", width: 2) }
        for point in line { paths += "<circle cx=\"\(point.0)\" cy=\"\(point.1)\" r=\"2.2\" fill=\"#dc2626\"/>" }
    }
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"960\" height=\"640\" viewBox=\"0 0 960 640\"><rect width=\"960\" height=\"640\" fill=\"white\"/><text x=\"16\" y=\"24\" font-family=\"sans-serif\" font-size=\"16\">\(id) · reference gray · production blue · samples red · \(result.status)</text>\(paths)</svg>"
}

private func path(_ points: [(Double,Double)], color: String, width: Double) -> String {
    let d = points.enumerated().map { index, p in "\(index == 0 ? "M" : "L")\(p.0),\(p.1)" }.joined(separator: " ")
    return "<path d=\"\(d)\" fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(width)\"/>"
}

try run()
