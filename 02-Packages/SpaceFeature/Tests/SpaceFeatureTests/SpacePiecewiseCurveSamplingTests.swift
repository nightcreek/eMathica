import Formula
import Testing
@testable import SpaceFeature

struct SpacePiecewiseCurveSamplingTests {
    let t: FormulaNode = .symbol("t")
    let lt: FormulaNode = .typedOperation(.lessThan)
    let le: FormulaNode = .typedOperation(.lessThanOrEqual)
    let zero: FormulaNode = .number("0")
    let one: FormulaNode = .number("1")
    let two: FormulaNode = .number("2")

    private func cases(_ values: [[FormulaNode]], _ conditions: [[FormulaNode]]) throws -> Formula {
        let branches = zip(values, conditions).enumerated().flatMap { row, pair in
            [FormulaTemplateBranchContent(.caseValue(row), content: pair.0),
             FormulaTemplateBranchContent(.caseCondition(row), content: pair.1)]
        }
        return try Formula(content: [.template(FormulaTemplate(kind: .piecewise(caseCount: values.count), branches: branches))])
    }

    private func jump() throws -> SpacePiecewiseParametricCurve {
        try .parse(x: Formula(content: [t]),
            y: cases([[zero], [.number("10")]], [[t, lt, zero], [zero, le, t]]),
            z: Formula(content: [zero]))
    }

    @Test func noEdgeCrossesJumpAtExactlySharedEndpointAndRespectsBudget() throws {
        let curve = try jump()
        let mesh = try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 8)
        #expect(mesh.vertices.count == 9)
        #expect(mesh.segmentCount == 7)
        #expect(mesh.vertices.contains { $0.x == 0 && $0.y == 10 })
        #expect(!mesh.vertices.contains { $0.x >= 0 && $0.y == 0 })
        for pair in stride(from: 0, to: mesh.segmentIndices.count, by: 2) {
            let a = mesh.vertices[Int(mesh.segmentIndices[pair])]
            let b = mesh.vertices[Int(mesh.segmentIndices[pair + 1])]
            #expect(a.y == b.y)
        }
    }

    @Test func preservesNarrowGapMissedByOrdinaryFixedGrid() throws {
        let a: FormulaNode = .number("0.01")
        let curve = try SpacePiecewiseParametricCurve.parse(x: Formula(content: [t]),
            y: cases([[zero], [zero]], [[t, lt, zero], [a, lt, t]]),
            z: Formula(content: [zero]))
        let mesh = try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 3)
        #expect(mesh.vertices.count == 4)
        #expect(mesh.segmentIndices == [0, 1, 2, 3])
        #expect(mesh.vertices[1].x < 0)
        #expect(mesh.vertices[2].x > 0.01)
    }

    @Test func intersectionAcrossCoordinateRowsAndViewport() throws {
        let curve = try SpacePiecewiseParametricCurve.parse(
            x: cases([[t], [t]], [[t, lt, zero], [one, le, t]]),
            y: cases([[t], [t]], [[t, lt, zero], [two, le, t]]),
            z: Formula(content: [t]))
        let bounds = curve.strips(in: -0.5...3).map(\.domain)
        #expect(bounds.count == 2)
        #expect(bounds[0].lower == -0.5 && bounds[0].includesLower)
        #expect(bounds[0].upper == 0 && !bounds[0].includesUpper)
        #expect(bounds[1].lower == 2 && bounds[1].includesLower)
        #expect(bounds[1].upper == 3 && bounds[1].includesUpper)
        let empty = try SpaceParametricCurveSampler().sample(curve, parameterRange: 0.25...0.5, subdivisions: 6)
        #expect(empty.vertices.isEmpty && empty.segmentIndices.isEmpty)
    }

    @Test func refusesToHideStripsWithInsufficientGlobalBudget() throws {
        let curve = try jump()
        #expect(throws: SpaceParametricCurveSamplingError.insufficientPiecewiseBudget) {
            try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 2)
        }
        let cancel = SpaceSamplingCancellation()
        cancel.cancel()
        #expect(throws: SpaceParametricCurveSamplingError.cancelled) {
            try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 8, cancellation: cancel)
        }
    }
}
