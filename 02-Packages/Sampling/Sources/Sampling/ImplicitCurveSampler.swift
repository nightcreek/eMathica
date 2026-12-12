import Foundation
import MathSemantics

/// Bounded 2D adaptive quadtree marching-squares sampler for implicit curves `F(x, y) = 0`.
enum ImplicitCurveSampler {
    private struct GridPointKey: Hashable {
        let ix: Int
        let iy: Int
    }

    private struct EdgeKey: Hashable {
        let a: GridPointKey
        let b: GridPointKey

        init(_ p0: GridPointKey, _ p1: GridPointKey) {
            if p0.iy < p1.iy || (p0.iy == p1.iy && p0.ix <= p1.ix) {
                self.a = p0
                self.b = p1
            } else {
                self.a = p1
                self.b = p0
            }
        }
    }

    private struct RawEdgeSegment {
        let startEdge: EdgeKey
        let endEdge: EdgeKey
        let start: CurveSample
        let end: CurveSample
    }

    private struct Cell {
        let ix: Int
        let iy: Int
        let step: Int
    }

    static func sample(
        _ request: CurveSamplingRequest,
        using capability: SamplingEvaluationCapability,
        cancellation: SamplingCancellation
    ) -> CurveSamplingResult {
        guard case .implicit(let rawExpression, let secondaryVariable) = request.definition else {
            return makeResult(
                request: request,
                capability: capability,
                status: .unsupported("expected implicit curve definition"),
                segments: [],
                diagnostics: [],
                evaluationCount: 0,
                refinementCount: 0
            )
        }

        let xRange = request.domain
        let yRange = request.viewport?.yRange ?? request.domain
        let maxEvals = max(1, request.budget.maximumEvaluations)
        // Reserve 35% of budget for edge zero-finding and pole verification so subdivision
        // never starves `edgeSample` of bisection/pole checks.
        let subdivisionMaxEvals = max(1, Int(Double(maxEvals) * 0.65))

        let (expression, activeDenominators): (Expr, [Expr]) = {
            guard let cleared = clearDenominators(rawExpression),
                  !cleared.denominators.isEmpty else {
                return (rawExpression, [])
            }
            let probeX = xRange.lowerBound + 0.371 * (xRange.upperBound - xRange.lowerBound)
            let probeY = yRange.lowerBound + 0.613 * (yRange.upperBound - yRange.lowerBound)
            guard case .value(let clearedVal) = capability.evaluate(
                cleared.expression,
                firstBinding: request.independentVariable,
                firstValue: probeX,
                secondBinding: secondaryVariable,
                secondValue: probeY
            ) else {
                return (rawExpression, [])
            }
            if case .value(let rawVal) = capability.evaluate(
                rawExpression,
                firstBinding: request.independentVariable,
                firstValue: probeX,
                secondBinding: secondaryVariable,
                secondValue: probeY
            ), clearedVal.isFinite, rawVal.isFinite, abs(clearedVal - rawVal) <= 1e-12 {
                // Capability ignores the `Expr` parameter (e.g., hardcoded test closure).
                return (rawExpression, [])
            }
            return (cleared.expression, cleared.denominators)
        }()

        let (baseNx, baseNy, maxDepth) = gridConfig(for: request.quality, maxEvals: maxEvals)
        // Reserve 2 extra integer subdivision levels (`step = 4` at `maxDepth`) so leaf cells
        // that straddle both a curve branch and a pole can be locally sub-refined.
        let scale = 1 << (maxDepth + 2)
        let fineNx = baseNx * scale
        let fineNy = baseNy * scale
        let dx = (xRange.upperBound - xRange.lowerBound) / Double(fineNx)
        let dy = (yRange.upperBound - yRange.lowerBound) / Double(fineNy)
        guard dx.isFinite, dx > 0, dy.isFinite, dy > 0 else {
            return makeResult(
                request: request,
                capability: capability,
                status: .evaluationFailure("invalid implicit sampling grid"),
                segments: [],
                diagnostics: [],
                evaluationCount: 0,
                refinementCount: 0
            )
        }

        var pointCache: [GridPointKey: Double?] = [:]
        pointCache.reserveCapacity(min(maxEvals, (baseNx + 1) * (baseNy + 1) * 4))
        var evaluationCount = 0
        var refinementCount = 0
        var diagnostics: [SamplingDiagnostic] = []
        var sawUnsupported: String?
        var sawFailure: String?

        func evalPoint(_ key: GridPointKey) -> Double? {
            if let cached = pointCache[key] {
                return cached
            }
            if evaluationCount >= maxEvals {
                return nil
            }
            let x = xRange.lowerBound + Double(key.ix) * dx
            let y = yRange.lowerBound + Double(key.iy) * dy
            evaluationCount += 1
            let result = capability.evaluate(
                expression,
                firstBinding: request.independentVariable,
                firstValue: x,
                secondBinding: secondaryVariable,
                secondValue: y
            )
            let value: Double?
            switch result {
            case .value(let v) where v.isFinite:
                value = v
            case .value:
                value = nil
                if diagnostics.count < 16 {
                    diagnostics.append(SamplingDiagnostic(parameterValue: x, kind: .nonFiniteValue))
                }
            case .undefined(let reason):
                value = nil
                if diagnostics.count < 16 {
                    diagnostics.append(SamplingDiagnostic(parameterValue: x, kind: .undefined(reason)))
                }
            case .indeterminate(let reason):
                value = nil
                if diagnostics.count < 16 {
                    diagnostics.append(SamplingDiagnostic(parameterValue: x, kind: .pointEvaluationIndeterminate(reason)))
                }
            case .unsupported(let reason):
                value = nil
                sawUnsupported = sawUnsupported ?? reason
            case .failure(let reason):
                value = nil
                sawFailure = sawFailure ?? reason
            case .budgetExceeded:
                value = nil
                sawFailure = sawFailure ?? "evaluator budget exceeded"
            }
            pointCache[key] = value
            return value
        }

        // Level 0 coarse grid
        var activeCells: [Cell] = []
        activeCells.reserveCapacity(baseNx * baseNy)
        for cy in 0..<baseNy {
            if cancellation.isCancelled {
                return makeResult(
                    request: request, capability: capability, status: .cancelled,
                    segments: [], diagnostics: diagnostics,
                    evaluationCount: evaluationCount, refinementCount: refinementCount
                )
            }
            for cx in 0..<baseNx {
                let cell = Cell(ix: cx * scale, iy: cy * scale, step: scale)
                _ = evalPoint(GridPointKey(ix: cell.ix, iy: cell.iy))
                _ = evalPoint(GridPointKey(ix: cell.ix + scale, iy: cell.iy))
                _ = evalPoint(GridPointKey(ix: cell.ix + scale, iy: cell.iy + scale))
                _ = evalPoint(GridPointKey(ix: cell.ix, iy: cell.iy + scale))
                if let unsupported = sawUnsupported {
                    return makeResult(
                        request: request, capability: capability, status: .unsupported(unsupported),
                        segments: [], diagnostics: diagnostics,
                        evaluationCount: evaluationCount, refinementCount: refinementCount
                    )
                }
                activeCells.append(cell)
            }
        }

        if let failure = sawFailure, evaluationCount == 0 {
            return makeResult(
                request: request, capability: capability, status: .evaluationFailure(failure),
                segments: [], diagnostics: diagnostics,
                evaluationCount: evaluationCount, refinementCount: refinementCount
            )
        }

        func cellIsInteresting(_ cell: Cell, allowNearZero: Bool) -> Bool {
            let x0 = xRange.lowerBound + Double(cell.ix) * dx
            let x1 = xRange.lowerBound + Double(cell.ix + cell.step) * dx
            let y0 = yRange.lowerBound + Double(cell.iy) * dy
            let y1 = yRange.lowerBound + Double(cell.iy + cell.step) * dy
            if let range = Interval2DBound.valueRange(
                of: expression,
                xVariable: request.independentVariable, xRange: x0...x1,
                yVariable: secondaryVariable, yRange: y0...y1
            ) {
                if range.lowerBound > 0 || range.upperBound < 0 {
                    return false
                }
            }

            let kBL = GridPointKey(ix: cell.ix, iy: cell.iy)
            let kBR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy)
            let kTR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy + cell.step)
            let kTL = GridPointKey(ix: cell.ix, iy: cell.iy + cell.step)
            guard let vBL = pointCache[kBL] ?? nil,
                  let vBR = pointCache[kBR] ?? nil,
                  let vTR = pointCache[kTR] ?? nil,
                  let vTL = pointCache[kTL] ?? nil else {
                return false
            }
            let mask = (vBL >= 0 ? 1 : 0) | (vBR >= 0 ? 2 : 0) | (vTR >= 0 ? 4 : 0) | (vTL >= 0 ? 8 : 0)
            if mask != 0 && mask != 15 { return true }
            // If finite interval arithmetic confirms 0 is inside F(X, Y), subdivide to discover
            // small closed loops or tangencies enclosed within the cell.
            if let range = Interval2DBound.valueRange(
                of: expression,
                xVariable: request.independentVariable, xRange: x0...x1,
                yVariable: secondaryVariable, yRange: y0...y1
            ), range.lowerBound.isFinite, range.upperBound.isFinite,
               range.lowerBound <= 0 && range.upperBound >= 0 {
                return true
            }
            if allowNearZero {
                let minAbs = min(abs(vBL), min(abs(vBR), min(abs(vTR), abs(vTL))))
                let maxV = max(vBL, max(vBR, max(vTR, vTL)))
                let minV = min(vBL, min(vBR, min(vTR, vTL)))
                let spread = maxV - minV
                if spread > 0 && minAbs <= spread * 1.25 {
                    return true
                }
            }
            return false
        }

        // Adaptive quadtree subdivision: refine only cells near the zero-level set,
        // prioritizing cells with observed corner sign changes before interval-only and
        // singularity-adjacent cells.
        var leafCells: [Cell] = []
        var level = 0
        while level < maxDepth && !activeCells.isEmpty {
            if cancellation.isCancelled {
                return makeResult(
                    request: request, capability: capability, status: .cancelled,
                    segments: [], diagnostics: diagnostics,
                    evaluationCount: evaluationCount, refinementCount: refinementCount
                )
            }
            let nextStep = activeCells[0].step / 2
            var signChangeCells: [Cell] = []
            var signChangeCoords: Set<GridPointKey> = []
            var intervalOnlyCells: [Cell] = []
            var candidateSingularityCells: [Cell] = []
            for cell in activeCells {
                let kBL = GridPointKey(ix: cell.ix, iy: cell.iy)
                let kBR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy)
                let kTR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy + cell.step)
                let kTL = GridPointKey(ix: cell.ix, iy: cell.iy + cell.step)
                if let vBL = pointCache[kBL] ?? nil,
                   let vBR = pointCache[kBR] ?? nil,
                   let vTR = pointCache[kTR] ?? nil,
                   let vTL = pointCache[kTL] ?? nil {
                    let mask = (vBL >= 0 ? 1 : 0) | (vBR >= 0 ? 2 : 0) | (vTR >= 0 ? 4 : 0) | (vTL >= 0 ? 8 : 0)
                    if mask != 0 && mask != 15 {
                        signChangeCells.append(cell)
                        signChangeCoords.insert(GridPointKey(ix: cell.ix, iy: cell.iy))
                        continue
                    }
                }
                if cellIsInteresting(cell, allowNearZero: level < 2) {
                    intervalOnlyCells.append(cell)
                    continue
                }
                let x0 = xRange.lowerBound + Double(cell.ix) * dx
                let x1 = xRange.lowerBound + Double(cell.ix + cell.step) * dx
                let y0 = yRange.lowerBound + Double(cell.iy) * dy
                let y1 = yRange.lowerBound + Double(cell.iy + cell.step) * dy
                if case .potentialSingularity = Interval2DBound.enclosure(
                    of: expression,
                    xVariable: request.independentVariable, xRange: x0...x1,
                    yVariable: secondaryVariable, yRange: y0...y1
                ) {
                    candidateSingularityCells.append(cell)
                }
            }
            var singularityAdjacentCells: [Cell] = []
            if !candidateSingularityCells.isEmpty && !signChangeCoords.isEmpty {
                let step = activeCells[0].step
                for cell in candidateSingularityCells {
                    var nearCurve = false
                    for dxCell in -1...1 where !nearCurve {
                        for dyCell in -1...1 {
                            if signChangeCoords.contains(GridPointKey(
                                ix: cell.ix + dxCell * step,
                                iy: cell.iy + dyCell * step
                            )) {
                                nearCurve = true
                                break
                            }
                        }
                    }
                    if nearCurve {
                        singularityAdjacentCells.append(cell)
                    }
                }
            }
            var nextCells: [Cell] = []
            for cell in signChangeCells + intervalOnlyCells + singularityAdjacentCells {
                if evaluationCount + 5 > subdivisionMaxEvals {
                    leafCells.append(cell)
                    continue
                }
                refinementCount += 1
                let mx = cell.ix + nextStep
                let my = cell.iy + nextStep
                _ = evalPoint(GridPointKey(ix: mx, iy: cell.iy))
                _ = evalPoint(GridPointKey(ix: cell.ix + cell.step, iy: my))
                _ = evalPoint(GridPointKey(ix: mx, iy: cell.iy + cell.step))
                _ = evalPoint(GridPointKey(ix: cell.ix, iy: my))
                _ = evalPoint(GridPointKey(ix: mx, iy: my))
                nextCells.append(Cell(ix: cell.ix, iy: cell.iy, step: nextStep))
                nextCells.append(Cell(ix: mx, iy: cell.iy, step: nextStep))
                nextCells.append(Cell(ix: mx, iy: my, step: nextStep))
                nextCells.append(Cell(ix: cell.ix, iy: my, step: nextStep))
            }
            activeCells = nextCells
            level += 1
        }
        leafCells.append(contentsOf: activeCells)

        var edgeCache: [EdgeKey: CurveSample?] = [:]
        var rawSegments: [RawEdgeSegment] = []

        func edgeSample(k0: GridPointKey, v0: Double, k1: GridPointKey, v1: Double) -> CurveSample? {
            let edgeKey = EdgeKey(k0, k1)
            if let cached = edgeCache[edgeKey] { return cached }

            var ax = xRange.lowerBound + Double(k0.ix) * dx
            var ay = yRange.lowerBound + Double(k0.iy) * dy
            var av = v0
            var bx = xRange.lowerBound + Double(k1.ix) * dx
            var by = yRange.lowerBound + Double(k1.iy) * dy
            var bv = v1
            let initialMaxAbs = max(abs(v0), abs(v1))
            let initialMinAbs = min(abs(v0), abs(v1))

            func satisfiesDenominators(x rx: Double, y ry: Double) -> Bool {
                for denomExpr in activeDenominators {
                    guard evaluationCount < maxEvals else { return true }
                    evaluationCount += 1
                    guard case .value(let dv) = capability.evaluate(
                        denomExpr,
                        firstBinding: request.independentVariable,
                        firstValue: rx,
                        secondBinding: secondaryVariable,
                        secondValue: ry
                    ), dv.isFinite, abs(dv) > 1e-6 else {
                        return false
                    }
                }
                return true
            }

            let sample: CurveSample?
            if av == 0 {
                sample = satisfiesDenominators(x: ax, y: ay) ? CurveSample(x: ax, y: ay, parameter: ax) : nil
            } else if bv == 0 {
                sample = satisfiesDenominators(x: bx, y: by) ? CurveSample(x: bx, y: by, parameter: bx) : nil
            } else {
                var sawSingularity = false
                let bisectionSteps = evaluationCount + 6 <= maxEvals ? 6 : (evaluationCount + 2 <= maxEvals ? 2 : 0)
                if bisectionSteps > 0 {
                    for _ in 0..<bisectionSteps {
                        let mx = 0.5 * (ax + bx)
                        let my = 0.5 * (ay + by)
                        evaluationCount += 1
                        refinementCount += 1
                        guard case .value(let mv) = capability.evaluate(
                            expression,
                            firstBinding: request.independentVariable,
                            firstValue: mx,
                            secondBinding: secondaryVariable,
                            secondValue: my
                        ), mv.isFinite else {
                            sawSingularity = true
                            break
                        }
                        if mv == 0 {
                            ax = mx; ay = my; av = 0
                            bx = mx; by = my; bv = 0
                            break
                        }
                        if (av < 0 && mv < 0) || (av > 0 && mv > 0) {
                            ax = mx; ay = my; av = mv
                        } else {
                            bx = mx; by = my; bv = mv
                        }
                    }
                }
                let finalMinAbs = min(abs(av), abs(bv))
                // Reject poles / vertical asymptotes where |F| fails to converge toward 0 as the bracket narrows.
                if sawSingularity
                    || finalMinAbs > max(initialMaxAbs * 2.0, 1.0)
                    || (bisectionSteps >= 4 && finalMinAbs >= initialMinAbs * 0.85 && finalMinAbs > 1.0) {
                    sample = nil
                } else {
                    // Three regula-falsi (false-position) polishing steps for sub-pixel accuracy (Desmos/GeoGebra style).
                    if av != 0 && bv != 0 && evaluationCount + 3 <= maxEvals {
                        for _ in 0..<3 {
                            let denom = av - bv
                            guard denom != 0 else { break }
                            let t = min(0.999, max(0.001, av / denom))
                            let sx = ax + t * (bx - ax)
                            let sy = ay + t * (by - ay)
                            evaluationCount += 1
                            refinementCount += 1
                            guard case .value(let sv) = capability.evaluate(
                                expression,
                                firstBinding: request.independentVariable,
                                firstValue: sx,
                                secondBinding: secondaryVariable,
                                secondValue: sy
                            ), sv.isFinite else {
                                break
                            }
                            if sv == 0 {
                                ax = sx; ay = sy; av = 0
                                bx = sx; by = sy; bv = 0
                                break
                            }
                            if (av < 0 && sv < 0) || (av > 0 && sv > 0) {
                                ax = sx; ay = sy; av = sv
                            } else {
                                bx = sx; by = sy; bv = sv
                            }
                        }
                    }
                    let denom = av - bv
                    let t = denom == 0 ? 0.5 : min(1.0, max(0.0, av / denom))
                    let rx = ax + t * (bx - ax)
                    let ry = ay + t * (by - ay)
                    let polishedMinAbs = min(abs(av), abs(bv))
                    let polishedMaxAbs = max(abs(av), abs(bv))
                    var isPole = false
                    if activeDenominators.isEmpty, (polishedMinAbs > 0.25 || polishedMaxAbs > 20.0) {
                        if evaluationCount < maxEvals {
                            evaluationCount += 1
                            if case .value(let rv) = capability.evaluate(
                                expression,
                                firstBinding: request.independentVariable,
                                firstValue: rx,
                                secondBinding: secondaryVariable,
                                secondValue: ry
                            ), rv.isFinite {
                                if abs(rv) > 2.0 {
                                    isPole = true
                                }
                            } else {
                                isPole = true
                            }
                        } else if polishedMinAbs > 1.0 {
                            isPole = true
                        }
                    }
                    sample = (!isPole && satisfiesDenominators(x: rx, y: ry))
                        ? CurveSample(x: rx, y: ry, parameter: rx)
                        : nil
                }
            }
            edgeCache[edgeKey] = sample
            return sample
        }

        var leafHead = 0
        while leafHead < leafCells.count {
            let cell = leafCells[leafHead]
            leafHead += 1
            let kBL = GridPointKey(ix: cell.ix, iy: cell.iy)
            let kBR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy)
            let kTR = GridPointKey(ix: cell.ix + cell.step, iy: cell.iy + cell.step)
            let kTL = GridPointKey(ix: cell.ix, iy: cell.iy + cell.step)
            guard let vBL = pointCache[kBL] ?? nil,
                  let vBR = pointCache[kBR] ?? nil,
                  let vTR = pointCache[kTR] ?? nil,
                  let vTL = pointCache[kTL] ?? nil else {
                continue
            }

            let mask = (vBL >= 0 ? 1 : 0) | (vBR >= 0 ? 2 : 0) | (vTR >= 0 ? 4 : 0) | (vTL >= 0 ? 8 : 0)
            if mask == 0 || mask == 15 { continue }

            func point(for edge: Int) -> (EdgeKey, CurveSample)? {
                let pair: (GridPointKey, Double, GridPointKey, Double) = switch edge {
                case 0: (kBL, vBL, kBR, vBR)
                case 1: (kBR, vBR, kTR, vTR)
                case 2: (kTL, vTL, kTR, vTR)
                default: (kBL, vBL, kTL, vTL)
                }
                guard let resolved = edgeSample(k0: pair.0, v0: pair.1, k1: pair.2, v1: pair.3) else {
                    return nil
                }
                return (EdgeKey(pair.0, pair.2), resolved)
            }

            let edgePairs: [(Int, Int)]
            switch mask {
            case 1, 14: edgePairs = [(3, 0)]
            case 2, 13: edgePairs = [(0, 1)]
            case 3, 12: edgePairs = [(3, 1)]
            case 4, 11: edgePairs = [(1, 2)]
            case 6, 9:  edgePairs = [(0, 2)]
            case 7, 8:  edgePairs = [(3, 2)]
            case 5:
                let centerPositive: Bool
                if evaluationCount < maxEvals,
                   case .value(let cv) = capability.evaluate(
                       expression,
                       firstBinding: request.independentVariable,
                       firstValue: xRange.lowerBound + (Double(cell.ix) + 0.5 * Double(cell.step)) * dx,
                       secondBinding: secondaryVariable,
                       secondValue: yRange.lowerBound + (Double(cell.iy) + 0.5 * Double(cell.step)) * dy
                   ), cv.isFinite {
                    evaluationCount += 1
                    centerPositive = cv >= 0
                } else {
                    centerPositive = (vBL + vBR + vTR + vTL) >= 0
                }
                edgePairs = centerPositive ? [(3, 2), (0, 1)] : [(3, 0), (1, 2)]
            case 10:
                let centerPositive: Bool
                if evaluationCount < maxEvals,
                   case .value(let cv) = capability.evaluate(
                       expression,
                       firstBinding: request.independentVariable,
                       firstValue: xRange.lowerBound + (Double(cell.ix) + 0.5 * Double(cell.step)) * dx,
                       secondBinding: secondaryVariable,
                       secondValue: yRange.lowerBound + (Double(cell.iy) + 0.5 * Double(cell.step)) * dy
                   ), cv.isFinite {
                    evaluationCount += 1
                    centerPositive = cv >= 0
                } else {
                    centerPositive = (vBL + vBR + vTR + vTL) >= 0
                }
                edgePairs = centerPositive ? [(3, 0), (1, 2)] : [(3, 2), (0, 1)]
            default:
                edgePairs = []
            }

            var resolvedPairs: [(EdgeKey, CurveSample, EdgeKey, CurveSample)] = []
            var hasMixedRootAndPole = false
            for (e0, e1) in edgePairs {
                let r0 = point(for: e0)
                let r1 = point(for: e1)
                if let (ek0, p0) = r0, let (ek1, p1) = r1 {
                    resolvedPairs.append((ek0, p0, ek1, p1))
                } else if r0 != nil || r1 != nil {
                    hasMixedRootAndPole = true
                }
            }

            // Locally sub-refine cells that straddle both a true root and a pole.
            if hasMixedRootAndPole, cell.step >= 2, evaluationCount + 5 <= subdivisionMaxEvals {
                refinementCount += 1
                let subStep = cell.step / 2
                let mx = cell.ix + subStep
                let my = cell.iy + subStep
                _ = evalPoint(GridPointKey(ix: mx, iy: cell.iy))
                _ = evalPoint(GridPointKey(ix: cell.ix + cell.step, iy: my))
                _ = evalPoint(GridPointKey(ix: mx, iy: cell.iy + cell.step))
                _ = evalPoint(GridPointKey(ix: cell.ix, iy: my))
                _ = evalPoint(GridPointKey(ix: mx, iy: my))
                leafCells.append(Cell(ix: cell.ix, iy: cell.iy, step: subStep))
                leafCells.append(Cell(ix: mx, iy: cell.iy, step: subStep))
                leafCells.append(Cell(ix: mx, iy: my, step: subStep))
                leafCells.append(Cell(ix: cell.ix, iy: my, step: subStep))
                continue
            }

            for (ek0, p0, ek1, p1) in resolvedPairs {
                rawSegments.append(RawEdgeSegment(startEdge: ek0, endEdge: ek1, start: p0, end: p1))
            }
        }

        let chained = chainSegments(rawSegments)
        return makeResult(
            request: request,
            capability: capability,
            status: .completed,
            segments: chained,
            diagnostics: diagnostics,
            evaluationCount: evaluationCount,
            refinementCount: refinementCount
        )
    }

    private struct ClearedRationalExpression {
        let expression: Expr
        let denominators: [Expr]
    }

    /// Rewrites rational implicit expressions (e.g. `x * y^2 - 1 / (x + y)`) into a pole-free
    /// numerator (`x * y^2 * (x + y) - 1`) while retaining the original denominators for exclusion.
    private static func clearDenominators(_ expr: Expr) -> ClearedRationalExpression? {
        guard let (num, denom, denoms) = reduceRational(expr, depth: 0),
              denom != nil, !denoms.isEmpty,
              exprNodeCount(num) <= 128 else {
            return nil
        }
        return ClearedRationalExpression(expression: num, denominators: denoms)
    }

    private static func reduceRational(
        _ expr: Expr,
        depth: Int
    ) -> (numerator: Expr, denominator: Expr?, denominators: [Expr])? {
        guard depth <= 12 else { return nil }
        switch expr {
        case .unary(let op, let operand) where op == .negate || op == .positive:
            guard let (n, d, denoms) = reduceRational(operand, depth: depth + 1) else { return nil }
            return (.unary(op, n), d, denoms)

        case .binary(.divide, let lhs, let rhs):
            guard let (nl, dl, denomsL) = reduceRational(lhs, depth: depth + 1),
                  let (nr, dr, denomsR) = reduceRational(rhs, depth: depth + 1) else {
                return nil
            }
            let num: Expr = if let dr { .binary(.multiply, nl, dr) } else { nl }
            let denom: Expr = if let dl { .binary(.multiply, dl, nr) } else { nr }
            return (num, denom, denomsL + denomsR + [nr])

        case .binary(.multiply, let lhs, let rhs):
            guard let (nl, dl, denomsL) = reduceRational(lhs, depth: depth + 1),
                  let (nr, dr, denomsR) = reduceRational(rhs, depth: depth + 1) else {
                return nil
            }
            let num: Expr = .binary(.multiply, nl, nr)
            let denom: Expr? = switch (dl, dr) {
            case (let l?, let r?): l == r ? l : .binary(.multiply, l, r)
            case (let l?, nil): l
            case (nil, let r?): r
            case (nil, nil): nil
            }
            return (num, denom, denomsL + denomsR)

        case .binary(let op, let lhs, let rhs) where op == .add || op == .subtract:
            guard let (nl, dl, denomsL) = reduceRational(lhs, depth: depth + 1),
                  let (nr, dr, denomsR) = reduceRational(rhs, depth: depth + 1) else {
                return nil
            }
            switch (dl, dr) {
            case (nil, nil):
                return (.binary(op, nl, nr), nil, denomsL + denomsR)
            case (let l?, nil):
                return (.binary(op, nl, .binary(.multiply, nr, l)), l, denomsL + denomsR)
            case (nil, let r?):
                return (.binary(op, .binary(.multiply, nl, r), nr), r, denomsL + denomsR)
            case (let l?, let r?):
                if l == r {
                    return (.binary(op, nl, nr), l, denomsL + denomsR)
                }
                let combinedNum = Expr.binary(op, .binary(.multiply, nl, r), .binary(.multiply, nr, l))
                return (combinedNum, .binary(.multiply, l, r), denomsL + denomsR)
            }

        default:
            return (expr, nil, [])
        }
    }

    private static func exprNodeCount(_ expr: Expr) -> Int {
        switch expr {
        case .number, .symbol, .pi:
            1
        case .unary(_, let operand),
             .sine(let operand), .cosine(let operand), .tangent(let operand),
             .hyperbolicSine(let operand), .hyperbolicCosine(let operand), .hyperbolicTangent(let operand),
             .arctangent(let operand), .exponential(let operand), .naturalLogarithm(let operand),
             .absoluteValue(let operand), .floor(let operand), .ceiling(let operand), .sign(let operand):
            1 + exprNodeCount(operand)
        case .binary(_, let lhs, let rhs),
             .logarithm(let lhs, let rhs),
             .minimum(let lhs, let rhs),
             .maximum(let lhs, let rhs):
            1 + exprNodeCount(lhs) + exprNodeCount(rhs)
        }
    }

    private static func gridConfig(for quality: SamplingQuality, maxEvals: Int) -> (nx: Int, ny: Int, depth: Int) {
        let (targetNx, targetNy, depth): (Int, Int, Int) = switch quality {
        case .interactivePreview: (36, 26, 3)
        case .standard: (56, 40, 4)
        case .highQuality: (72, 52, 5)
        }
        // Ensure coarse grid fits within 60% of budget so refinement has room to run.
        let coarseCap = max(4, Int(Double(maxEvals) * 0.6))
        var nx = targetNx
        var ny = targetNy
        while (nx + 1) * (ny + 1) > coarseCap && nx > 4 && ny > 4 {
            nx = max(4, nx - 2)
            ny = max(4, ny - 2)
        }
        return (nx, ny, depth)
    }

    private static func chainSegments(_ raw: [RawEdgeSegment]) -> [CurveSegment] {
        guard !raw.isEmpty else { return [] }
        var adjacency: [EdgeKey: [Int]] = [:]
        adjacency.reserveCapacity(raw.count * 2)
        for (index, seg) in raw.enumerated() {
            adjacency[seg.startEdge, default: []].append(index)
            adjacency[seg.endEdge, default: []].append(index)
        }

        var used = Array(repeating: false, count: raw.count)
        var result: [CurveSegment] = []

        for seed in raw.indices where !used[seed] {
            used[seed] = true
            let first = raw[seed]
            var points = [first.start, first.end]
            var headEdge = first.startEdge
            var tailEdge = first.endEdge

            while let nextIndex = adjacency[tailEdge]?.first(where: { !used[$0] }) {
                used[nextIndex] = true
                let seg = raw[nextIndex]
                if seg.startEdge == tailEdge {
                    points.append(seg.end)
                    tailEdge = seg.endEdge
                } else {
                    points.append(seg.start)
                    tailEdge = seg.startEdge
                }
            }

            var prefix: [CurveSample] = []
            while let prevIndex = adjacency[headEdge]?.first(where: { !used[$0] }) {
                used[prevIndex] = true
                let seg = raw[prevIndex]
                if seg.endEdge == headEdge {
                    prefix.append(seg.start)
                    headEdge = seg.startEdge
                } else {
                    prefix.append(seg.end)
                    headEdge = seg.endEdge
                }
            }
            if !prefix.isEmpty {
                points = prefix.reversed() + points
            }
            result.append(CurveSegment(samples: points))
        }

        return result
    }

    private static func makeResult(
        request: CurveSamplingRequest,
        capability: SamplingEvaluationCapability,
        status: CurveSamplingStatus,
        segments: [CurveSegment],
        diagnostics: [SamplingDiagnostic],
        evaluationCount: Int,
        refinementCount: Int
    ) -> CurveSamplingResult {
        let provenance = SamplingProvenance(
            algorithmIdentifier: "implicit-quadtree-marching-squares",
            algorithmVersion: 2,
            evaluatorRevision: capability.revision,
            evaluatorMethod: capability.method,
            quality: request.quality,
            connectionEvidence: .viewportPixelMidpointDeviationEstimate,
            conditionEvidence: []
        )
        return CurveSamplingResult(
            basis: request.basis(evaluatorRevision: capability.revision),
            status: status,
            segments: segments,
            recoverySegments: [],
            diagnostics: diagnostics,
            evaluationCount: evaluationCount,
            refinementCount: refinementCount,
            maximumObservedMidpointDeviation: nil,
            provenance: provenance,
            nativeProducerTrace: nil,
            effectiveBudget: request.budget
        )
    }

    enum RegionClassification: Equatable, Sendable {
        case inside
        case outside
        case boundary
    }

    struct RegionCell: Equatable, Sendable {
        let xRange: ClosedRange<Double>
        let yRange: ClosedRange<Double>
        let classification: RegionClassification
    }

    /// Classifies a 2D rectangular grid for `F(x, y) <= 0` (or `<`, `>=`, `>`) using 2D interval enclosures.
    static func classifyRegions(
        expression: Expr,
        xVariable: Symbol,
        xDomain: SamplingDomain,
        yVariable: Symbol,
        yDomain: SamplingDomain,
        relation: ComparisonRelation,
        depth: Int = 3
    ) -> [RegionCell] {
        var leaves: [RegionCell] = []
        func visit(x: ClosedRange<Double>, y: ClosedRange<Double>, level: Int) {
            if let range = Interval2DBound.valueRange(
                of: expression, xVariable: xVariable, xRange: x, yVariable: yVariable, yRange: y
            ) {
                let classified: RegionClassification? = switch relation {
                case .lessThan:
                    range.upperBound < 0 ? .inside : (range.lowerBound >= 0 ? .outside : nil)
                case .lessThanOrEqual:
                    range.upperBound <= 0 ? .inside : (range.lowerBound > 0 ? .outside : nil)
                case .greaterThan:
                    range.lowerBound > 0 ? .inside : (range.upperBound <= 0 ? .outside : nil)
                case .greaterThanOrEqual:
                    range.lowerBound >= 0 ? .inside : (range.upperBound < 0 ? .outside : nil)
                case .equal:
                    (range.lowerBound > 0 || range.upperBound < 0) ? .outside : nil
                case .notEqual:
                    (range.lowerBound > 0 || range.upperBound < 0) ? .inside : nil
                }
                if let classified {
                    leaves.append(RegionCell(xRange: x, yRange: y, classification: classified))
                    return
                }
            }
            guard level < depth else {
                leaves.append(RegionCell(xRange: x, yRange: y, classification: .boundary))
                return
            }
            let mx = (x.lowerBound + x.upperBound) * 0.5
            let my = (y.lowerBound + y.upperBound) * 0.5
            visit(x: x.lowerBound...mx, y: y.lowerBound...my, level: level + 1)
            visit(x: mx...x.upperBound, y: y.lowerBound...my, level: level + 1)
            visit(x: x.lowerBound...mx, y: my...y.upperBound, level: level + 1)
            visit(x: mx...x.upperBound, y: my...y.upperBound, level: level + 1)
        }
        visit(x: xDomain.lowerBound...xDomain.upperBound, y: yDomain.lowerBound...yDomain.upperBound, level: 0)
        return leaves
    }
}

/// Outward-rounded 2D interval enclosure evaluator for `Expr` over `(x, y)` boxes.
enum Interval2DBound {
    private struct BoxInterval {
        let lower: Double
        let upper: Double

        init(_ lower: Double, _ upper: Double) {
            self.lower = lower
            self.upper = upper
        }

        var isFinite: Bool { lower.isFinite && upper.isFinite && lower <= upper }
        var containsZero: Bool { lower <= 0 && upper >= 0 }

        func adding(_ other: BoxInterval) -> BoxInterval? {
            let r = BoxInterval((lower + other.lower).nextDown, (upper + other.upper).nextUp)
            return r.isFinite ? r : nil
        }

        func subtracting(_ other: BoxInterval) -> BoxInterval? {
            let r = BoxInterval((lower - other.upper).nextDown, (upper - other.lower).nextUp)
            return r.isFinite ? r : nil
        }

        func multiplied(by other: BoxInterval) -> BoxInterval? {
            let a = lower * other.lower, b = lower * other.upper
            let c = upper * other.lower, d = upper * other.upper
            let r = BoxInterval(min(min(a, b), min(c, d)).nextDown, max(max(a, b), max(c, d)).nextUp)
            return r.isFinite ? r : nil
        }

        func squared() -> BoxInterval? {
            if lower >= 0 {
                let r = BoxInterval((lower * lower).nextDown, (upper * upper).nextUp)
                return r.isFinite ? r : nil
            }
            if upper <= 0 {
                let r = BoxInterval((upper * upper).nextDown, (lower * lower).nextUp)
                return r.isFinite ? r : nil
            }
            let r = BoxInterval(0, max(lower * lower, upper * upper).nextUp)
            return r.isFinite ? r : nil
        }

        func divided(by other: BoxInterval) -> BoxInterval? {
            guard !other.containsZero else { return nil }
            let inv = BoxInterval((1.0 / other.upper).nextDown, (1.0 / other.lower).nextUp)
            guard inv.isFinite else { return nil }
            return multiplied(by: inv)
        }
    }

    enum Interval2DEnclosure {
        case bounded(ClosedRange<Double>)
        case potentialSingularity
        case unsupported
    }

    static func enclosure(
        of expression: Expr,
        xVariable: Symbol,
        xRange: ClosedRange<Double>,
        yVariable: Symbol,
        yRange: ClosedRange<Double>
    ) -> Interval2DEnclosure {
        guard xRange.lowerBound.isFinite, xRange.upperBound.isFinite, xRange.lowerBound <= xRange.upperBound,
              yRange.lowerBound.isFinite, yRange.upperBound.isFinite, yRange.lowerBound <= yRange.upperBound else {
            return .unsupported
        }
        var sawSingularity = false
        if let box = eval(
            expression,
            xVar: xVariable, xBox: BoxInterval(xRange.lowerBound, xRange.upperBound),
            yVar: yVariable, yBox: BoxInterval(yRange.lowerBound, yRange.upperBound),
            sawSingularity: &sawSingularity
        ), box.isFinite {
            return .bounded(box.lower...box.upper)
        }
        return sawSingularity ? .potentialSingularity : .unsupported
    }

    static func valueRange(
        of expression: Expr,
        xVariable: Symbol,
        xRange: ClosedRange<Double>,
        yVariable: Symbol,
        yRange: ClosedRange<Double>
    ) -> ClosedRange<Double>? {
        if case .bounded(let range) = enclosure(
            of: expression,
            xVariable: xVariable, xRange: xRange,
            yVariable: yVariable, yRange: yRange
        ) {
            return range
        }
        return nil
    }

    private static func eval(
        _ expression: Expr,
        xVar: Symbol, xBox: BoxInterval,
        yVar: Symbol, yBox: BoxInterval,
        sawSingularity: inout Bool
    ) -> BoxInterval? {
        switch expression {
        case .number(let number):
            let d = Double(number.numerator) / Double(number.denominator)
            guard d.isFinite else { return nil }
            return BoxInterval(d.nextDown, d.nextUp)
        case .pi:
            return BoxInterval(Double.pi.nextDown, Double.pi.nextUp)
        case .symbol(let symbol):
            if symbol == xVar { return xBox }
            if symbol == yVar { return yBox }
            return nil
        case .unary(let op, let operand):
            guard let v = eval(operand, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            switch op {
            case .positive: return v
            case .negate: return BoxInterval(-v.upper, -v.lower)
            case .squareRoot:
                guard v.lower >= 0 else {
                    if v.upper >= 0 { sawSingularity = true }
                    return nil
                }
                return BoxInterval(sqrt(v.lower).nextDown, sqrt(v.upper).nextUp)
            }
        case .binary(let op, let lhs, let rhs):
            guard let l = eval(lhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            if op == .power {
                guard case .number(let exp) = rhs, exp.denominator == 1, (0...8).contains(exp.numerator) else {
                    return nil
                }
                if exp.numerator == 0 { return BoxInterval(1, 1) }
                if exp.numerator == 2 { return l.squared() }
                var acc = l
                for _ in 1..<exp.numerator {
                    guard let next = acc.multiplied(by: l) else { return nil }
                    acc = next
                }
                return acc
            }
            guard let r = eval(rhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            switch op {
            case .add: return l.adding(r)
            case .subtract: return l.subtracting(r)
            case .multiply: return lhs == rhs ? l.squared() : l.multiplied(by: r)
            case .divide:
                if r.containsZero {
                    sawSingularity = true
                    return nil
                }
                return l.divided(by: r)
            case .power: return nil
            }
        case .sine(let arg):
            guard let _ = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(-1, 1)
        case .cosine(let arg):
            guard let _ = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(-1, 1)
        case .tangent(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            let loIndex = floor((v.lower - .pi * 0.5) / .pi)
            let hiIndex = floor((v.upper - .pi * 0.5) / .pi)
            if loIndex != hiIndex || (v.upper - v.lower) >= .pi {
                sawSingularity = true
                return nil
            }
            let lo = tan(v.lower).nextDown, hi = tan(v.upper).nextUp
            guard lo.isFinite, hi.isFinite, lo <= hi else {
                sawSingularity = true
                return nil
            }
            return BoxInterval(lo, hi)
        case .exponential(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            let lo = exp(v.lower).nextDown, hi = exp(v.upper).nextUp
            guard lo.isFinite, hi.isFinite else { return nil }
            return BoxInterval(lo, hi)
        case .naturalLogarithm(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity), v.lower > 0 else {
                sawSingularity = true
                return nil
            }
            let lo = log(v.lower).nextDown, hi = log(v.upper).nextUp
            guard lo.isFinite, hi.isFinite else { return nil }
            return BoxInterval(lo, hi)
        case .absoluteValue(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            if v.lower >= 0 { return v }
            if v.upper <= 0 { return BoxInterval(-v.upper, -v.lower) }
            return BoxInterval(0, max(-v.lower, v.upper))
        case .hyperbolicTangent(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(tanh(v.lower).nextDown, tanh(v.upper).nextUp)
        case .hyperbolicSine(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            let lo = sinh(v.lower).nextDown, hi = sinh(v.upper).nextUp
            guard lo.isFinite, hi.isFinite else { return nil }
            return BoxInterval(lo, hi)
        case .hyperbolicCosine(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            let hi = cosh(max(abs(v.lower), abs(v.upper))).nextUp
            guard hi.isFinite else { return nil }
            let lo = v.containsZero ? 1.0 : cosh(min(abs(v.lower), abs(v.upper))).nextDown
            return BoxInterval(lo, hi)
        case .arctangent(let arg):
            guard let v = eval(arg, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(atan(v.lower).nextDown, atan(v.upper).nextUp)
        case .minimum(let lhs, let rhs):
            guard let l = eval(lhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity),
                  let r = eval(rhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(min(l.lower, r.lower), min(l.upper, r.upper))
        case .maximum(let lhs, let rhs):
            guard let l = eval(lhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity),
                  let r = eval(rhs, xVar: xVar, xBox: xBox, yVar: yVar, yBox: yBox, sawSingularity: &sawSingularity) else { return nil }
            return BoxInterval(max(l.lower, r.lower), max(l.upper, r.upper))
        case .logarithm, .floor, .ceiling, .sign:
            return nil
        }
    }
}
