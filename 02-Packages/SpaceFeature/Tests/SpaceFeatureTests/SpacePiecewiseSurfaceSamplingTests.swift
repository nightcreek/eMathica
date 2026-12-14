import Foundation
import Formula
import Testing
@testable import SpaceFeature

struct SpacePiecewiseSurfaceSamplingTests {
    let u: FormulaNode = .symbol("u")
    let v: FormulaNode = .symbol("v")
    let zero: FormulaNode = .number("0")
    let one: FormulaNode = .number("1")
    let less: FormulaNode = .typedOperation(.lessThan)
    let atMost: FormulaNode = .typedOperation(.lessThanOrEqual)

    private func tuple(first: [FormulaNode], second: [FormulaNode]) throws -> SpaceKeyboardParametricFormula {
        let z = try FormulaTemplate(kind: .piecewise(caseCount: 2), branches: [
            .init(.caseValue(0), content: [v]),
            .init(.caseCondition(0), content: first),
            .init(.caseValue(1), content: [v, .typedOperation(.add), .number("10")]),
            .init(.caseCondition(1), content: second),
        ])
        return try SpaceKeyboardParametricFormula(Formula(content: [.template(
            FormulaTemplate(kind: .parametric(dimensions: 3), branches: [
                .init(.component(0), content: [u]), .init(.component(1), content: [v]),
                .init(.component(2), content: [.template(z)]),
            ])
        )]))
    }

    private func parse(_ input: SpaceKeyboardParametricFormula) throws -> SpaceParametricSurfacePlotDefinition {
        try .parse(xFormula: input.x, yFormula: input.y, zFormula: input.z)
    }

    @Test func keyboardTemplateKeepsBothPatchesSeparateAndRoundTripsAuthorFormulas() throws {
        let input = try tuple(first: [u, less, zero], second: [zero, atMost, u])
        let parsed = try parse(input)
        #expect(parsed.evaluate(uValue: -0.5, vValue: 0.5) == .point(SpacePoint3D(x: -0.5, y: 0.5, z: 0.5)))
        #expect(parsed.evaluate(uValue: 0, vValue: 0.5) == .point(SpacePoint3D(x: 0, y: 0.5, z: 10.5)))

        let document = try SpaceParametricSurfaceDocument(
            xFormula: input.x, yFormula: input.y, zFormula: input.z,
            uLowerFormula: SpaceFormulaRealParser.parseFormula("-1"),
            uUpperFormula: Formula(content: [one]),
            vLowerFormula: Formula(content: [zero]), vUpperFormula: Formula(content: [one]), subdivisions: 8
        )
        let restored = try JSONDecoder().decode(SpaceParametricSurfaceDocument.self, from: JSONEncoder().encode(document))
        let reopened = try SpaceParametricSurfacePlotDefinition.parse(
            xFormula: restored.xFormula, yFormula: restored.yFormula, zFormula: restored.zFormula
        )
        let mesh = try SpaceParametricSurfaceSampler().sample(
            reopened, uRange: -1...1, vRange: 0...1, subdivisions: 8, identity: restored.id
        )
        #expect(mesh.identity == document.id)
        #expect(mesh.vertices.count == 81)
        #expect(mesh.omittedParameterSamples == 0)
        #expect(mesh.unstitchedBranchCells == 8)
        #expect(mesh.triangleCount == 112)
        for index in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
            let flags = mesh.triangleIndices[index..<(index + 3)].map { mesh.vertices[Int($0)].z >= 10 }
            #expect(flags.allSatisfy { $0 == flags.first })
        }
    }

    @Test func narrowHoleDoesNotBridgeEvenIfItContainsNoGridNode() throws {
        let parsed = try parse(tuple(first: [u, less, zero], second: [.number("0.01"), less, u]))
        #expect(parsed.evaluate(uValue: 0.005, vValue: 0.5) == .outsideDomain)
        let mesh = try SpaceParametricSurfaceSampler().sample(parsed, uRange: -1...1, vRange: 0...1, subdivisions: 3)
        #expect(mesh.vertices.count == 16)
        #expect(mesh.unstitchedBranchCells == 3)
        #expect(mesh.triangleCount == 12)
    }

    @Test func acceptsOnlyNonOverlappingURangesInTheHeight() throws {
        let overlap = try tuple(first: [u, atMost, zero], second: [zero, atMost, u])
        #expect(throws: SpacePiecewiseParameter.Failure.overlappingRows(0, 1)) { try parse(overlap) }
        let wrongParameter = try tuple(first: [v, less, zero], second: [zero, atMost, v])
        #expect(throws: SpaceSurfaceExpressionError.self) { try parse(wrongParameter) }
        let valid = try tuple(first: [u, less, zero], second: [zero, atMost, u])
        #expect(throws: SpaceSurfaceExpressionError.self) {
            try SpaceParametricSurfacePlotDefinition.parse(xFormula: valid.z, yFormula: valid.y, zFormula: valid.x)
        }
    }
}
