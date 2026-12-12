import Foundation
import Formula
import FormulaUI
import MathSemantics
import NumericalComputation
@testable import SpaceFeature
import Testing

@Test func exactCoordinateParserAcceptsRationalDisplayValues() throws {
    #expect(try SpaceExactCoordinateParser.parse("-5/4") == ExactNumber(numerator: -5, denominator: 4))
    #expect(try SpaceExactCoordinateParser.parse("6/3") == ExactNumber(numerator: 2))
    #expect(throws: SpaceExactCoordinateParser.ParseError.numberOutOfRange("1/0")) {
        _ = try SpaceExactCoordinateParser.parse("1/0")
    }
}

private func exact(_ value: String) throws -> Expr {
    .number(try ExactNumber(decimalLexeme: value))
}

@Test func cancelledPlotRequestsAreRejectedByEverySpaceSampler() throws {
    let cancellation = SpaceSamplingCancellation()
    cancellation.cancel()

    let explicit = try SpaceSurfaceExpressionParser.parse("x + y")
    #expect(throws: SpaceSurfaceSamplingError.cancelled) {
        try SpaceSurfaceSampler().sample(explicit, domain: -1...1, subdivisions: 2, cancellation: cancellation)
    }

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0")
    #expect(throws: SpaceParametricCurveSamplingError.cancelled) {
        try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 2, cancellation: cancellation)
    }

    let parameterSurface = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0")
    #expect(throws: SpaceParametricSurfaceSamplingError.cancelled) {
        try SpaceParametricSurfaceSampler().sample(
            parameterSurface, uRange: -1...1, vRange: -1...1, subdivisions: 2, cancellation: cancellation
        )
    }

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("x^2 + y^2 + z^2 - 1")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    #expect(throws: SpaceImplicitSurfaceSamplingError.cancelled) {
        try SpaceImplicitSurfaceSampler().sample(implicit, domain: domain, subdivisions: 8, cancellation: cancellation)
    }
}

@Test func surfaceSamplerCancellationPollingBoundsInnerRowWork() {
    for subdivisions in [2, 16, 40, 48, 256] {
        let checkpoints = [0] + (1...subdivisions).filter(SpaceSamplingCancellationPolling.shouldPoll(at:))
            + [subdivisions + 1]
        let largestGap = zip(checkpoints, checkpoints.dropFirst()).map { $0.1 - $0.0 }.max() ?? 0
        #expect(largestGap <= SpaceSamplingCancellationPolling.interval)
    }
}

@Test func implicitSphereSamplerProducesFiniteZeroSetTriangles() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("x^2 + y^2 + z^2 - 1")
    let domain = try SpaceImplicitSurfaceDomain(x: -1.5...1.5, y: -1.5...1.5, z: -1.5...1.5)
    let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 16)

    #expect(mesh.triangleCount > 0)
    #expect(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(mesh.triangleIndices.allSatisfy { Int($0) < mesh.vertices.count })
    #expect(mesh.vertices.allSatisfy {
        abs($0.x * $0.x + $0.y * $0.y + $0.z * $0.z - 1) < 0.2
    })
    #expect(mesh.omittedGridPoints == 0)
    #expect(mesh.skippedCells == 0)
    for offset in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
        let a = mesh.vertices[Int(mesh.triangleIndices[offset])]
        let b = mesh.vertices[Int(mesh.triangleIndices[offset + 1])]
        let c = mesh.vertices[Int(mesh.triangleIndices[offset + 2])]
        let ab = (b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = (c.x - a.x, c.y - a.y, c.z - a.z)
        let normal = (
            ab.1 * ac.2 - ab.2 * ac.1,
            ab.2 * ac.0 - ab.0 * ac.2,
            ab.0 * ac.1 - ab.1 * ac.0
        )
        #expect(normal.0 * (a.x + b.x + c.x) + normal.1 * (a.y + b.y + c.y) + normal.2 * (a.z + b.z + c.z) > 0)
    }
}

@Test func implicitPlaneAlignedWithZeroGridLayerProducesTriangles() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
    #expect(mesh.triangleCount > 0)
    #expect(mesh.vertices.allSatisfy { $0.z == 0 })
    for offset in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
        let a = mesh.vertices[Int(mesh.triangleIndices[offset])]
        let b = mesh.vertices[Int(mesh.triangleIndices[offset + 1])]
        let c = mesh.vertices[Int(mesh.triangleIndices[offset + 2])]
        let ab = (b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = (c.x - a.x, c.y - a.y, c.z - a.z)
        let normal = (
            ab.1 * ac.2 - ab.2 * ac.1,
            ab.2 * ac.0 - ab.0 * ac.2,
            ab.0 * ac.1 - ab.1 * ac.0
        )
        #expect(normal.0 != 0 || normal.1 != 0 || normal.2 != 0)
        #expect(normal.2 > 0)
    }
}

@Test func implicitPlaneInterpolationAndWindingFollowFormulaSign() throws {
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let cases: [(formula: String, expectedZ: Double, winding: Double)] = [
        ("z - 0.13", 0.13, 1),
        ("0.13 - z", 0.13, -1),
    ]

    for item in cases {
        let definition = try SpaceImplicitSurfaceExpressionParser.parse(item.formula)
        let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
        #expect(mesh.triangleCount > 0)
        #expect(mesh.vertices.allSatisfy { abs($0.z - item.expectedZ) < 1e-12 })
        for offset in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
            let a = mesh.vertices[Int(mesh.triangleIndices[offset])]
            let b = mesh.vertices[Int(mesh.triangleIndices[offset + 1])]
            let c = mesh.vertices[Int(mesh.triangleIndices[offset + 2])]
            let ab = (b.x - a.x, b.y - a.y, b.z - a.z)
            let ac = (c.x - a.x, c.y - a.y, c.z - a.z)
            let normalZ = ab.0 * ac.1 - ab.1 * ac.0
            #expect(normalZ * item.winding > 0)
        }
    }
}

@Test func implicitObliquePlaneInterpolationAndWindingFollowGradient() throws {
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let cases: [(formula: String, gradient: (Double, Double, Double))] = [
        ("x + 2 * y - 3 * z + 0.13", (1, 2, -3)),
        ("-x - 2 * y + 3 * z - 0.13", (-1, -2, 3)),
    ]

    for item in cases {
        let definition = try SpaceImplicitSurfaceExpressionParser.parse(item.formula)
        let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
        #expect(mesh.triangleCount > 0)
        #expect(mesh.vertices.allSatisfy {
            abs($0.x + 2 * $0.y - 3 * $0.z + 0.13) < 1e-12
        })
        for offset in stride(from: 0, to: mesh.triangleIndices.count, by: 3) {
            let a = mesh.vertices[Int(mesh.triangleIndices[offset])]
            let b = mesh.vertices[Int(mesh.triangleIndices[offset + 1])]
            let c = mesh.vertices[Int(mesh.triangleIndices[offset + 2])]
            let ab = (b.x - a.x, b.y - a.y, b.z - a.z)
            let ac = (c.x - a.x, c.y - a.y, c.z - a.z)
            let normal = (
                ab.1 * ac.2 - ab.2 * ac.1,
                ab.2 * ac.0 - ab.0 * ac.2,
                ab.0 * ac.1 - ab.1 * ac.0
            )
            let orientation = normal.0 * item.gradient.0
                + normal.1 * item.gradient.1
                + normal.2 * item.gradient.2
            #expect(orientation > 0)
        }
    }
}

@Test func spaceParsesNaturalLogarithmThroughSharedFormulaSemantics() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("ln(x)")
    guard case .naturalLogarithm(.symbol(let symbol)) = parsed.expression else {
        Issue.record("Expected ln(x) to lower to the shared natural-logarithm expression")
        return
    }
    #expect(symbol.name == "x")
}

@Test func spaceParsesAndEvaluatesBaseLogarithmThroughSharedSemantics() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("log(2, 8)")
    #expect(parsed.expression == .logarithm(base: try exact("2"), argument: try exact("8")))
    #expect(parsed.evaluate(xValue: 0, yValue: 0) == .value(3))
    #expect(throws: SpaceSurfaceExpressionError.self) {
        _ = try SpaceSurfaceExpressionParser.parse("log(x)")
    }
}

@Test func structuredBaseLogarithmIsEvaluatedDirectlyAsAParametricCurveFormula() throws {
    let xFormula = try SpaceSurfaceExpressionParser.parse("log(2, 8)").formula
    let yFormula = try SpaceSurfaceExpressionParser.parse("0").formula
    let zFormula = try SpaceSurfaceExpressionParser.parse("0").formula
    let curve = try SpaceParametricCurveExpressionParser.parse(
        xFormula: xFormula,
        yFormula: yFormula,
        zFormula: zFormula,
        sourceText: "(log(2, 8), 0, 0)"
    )

    #expect(curve.evaluate(parameterValue: 0) == .point(SpacePoint3D(x: 3, y: 0, z: 0)))
    let mesh = try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 2)
    #expect(mesh.vertices == [
        SpacePoint3D(x: 3, y: 0, z: 0),
        SpacePoint3D(x: 3, y: 0, z: 0),
        SpacePoint3D(x: 3, y: 0, z: 0),
    ])
    #expect(mesh.segmentCount == 2)
}

@Test func structuredBaseLogarithmIsEvaluatedDirectlyAsAParametricSurfaceFormula() throws {
    let xFormula = try SpaceSurfaceExpressionParser.parse("1").formula
    let yFormula = try SpaceSurfaceExpressionParser.parse("2").formula
    let zFormula = try SpaceSurfaceExpressionParser.parse("log(2, 8)").formula
    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        xFormula: xFormula,
        yFormula: yFormula,
        zFormula: zFormula,
        sourceText: "(1, 2, log(2, 8))"
    )

    #expect(surface.evaluate(uValue: 1, vValue: -1) == .point(SpacePoint3D(x: 1, y: 2, z: 3)))
    let mesh = try SpaceParametricSurfaceSampler().sample(surface, uRange: 0...1, vRange: -1...0, subdivisions: 2)
    #expect(mesh.vertices.allSatisfy { $0.z == 3 })
    #expect(mesh.triangleCount == 8)
}

@Test func floorAndCeilingFlowThroughSpaceExpressionEvaluation() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("floor(x) + ceil(y)")
    #expect(parsed.expression == .binary(.add, .floor(.symbol(parsed.x)), .ceiling(.symbol(parsed.y))))
    #expect(parsed.evaluate(xValue: -1.2, yValue: 1.2) == .value(0))
}

@Test func signFlowsThroughSpaceExpressionEvaluation() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("sgn(x)")
    #expect(parsed.expression == .sign(.symbol(parsed.x)))
    #expect(parsed.evaluate(xValue: -1.2, yValue: 0) == .value(-1))
    #expect(try SpaceSurfaceExpressionParser.parse("sgn(y)").evaluate(xValue: 0, yValue: 0) == .value(0))
}

@Test func minimumAndMaximumFlowThroughSpaceExpressionEvaluation() throws {
    let minimum = try SpaceSurfaceExpressionParser.parse("min(x, y)")
    let maximum = try SpaceSurfaceExpressionParser.parse("max(x + 1, y)")
    #expect(minimum.evaluate(xValue: -2, yValue: 3) == .value(-2))
    #expect(maximum.evaluate(xValue: -2, yValue: 3) == .value(3))
}

@Test func explicitSurfaceMeshSamplesSharedScalarFunctionExpressions() throws {
    let definition = try SpaceSurfaceExpressionParser.parse(
        "floor(x) + ceil(y) + sgn(x) + min(x, y) + max(x, y)"
    )
    let mesh = try SpaceSurfaceSampler().sample(
        definition,
        xDomain: -1...1,
        yDomain: -1...1,
        subdivisions: 2
    )

    #expect(mesh.gridSideLength == 3)
    #expect(mesh.omittedGridPoints == 0)
    #expect(mesh.triangleCount == 8)
    #expect(mesh.vertices.map(\.z) == [-5, -2, 1, -3, 0, 3, -1, 2, 5])
}

@Test func arctangentFlowsThroughSpaceExpressionEvaluation() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("arctan(x)")
    #expect(parsed.evaluate(xValue: 1, yValue: 0) == .value(Double.pi / 4))
}

@Test func hyperbolicTangentFlowsThroughSpaceExpressionEvaluation() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("tanh(x)")
    #expect(parsed.expression == .hyperbolicTangent(.symbol(parsed.x)))
    #expect(parsed.evaluate(xValue: 1, yValue: 0) == .value(Foundation.tanh(1)))
}

@Test func hyperbolicSineAndCosineFlowThroughSpaceExpressionEvaluation() throws {
    let sinh = try SpaceSurfaceExpressionParser.parse("sinh(x)")
    let cosh = try SpaceSurfaceExpressionParser.parse("cosh(y)")
    #expect(sinh.expression == .hyperbolicSine(.symbol(sinh.x)))
    #expect(cosh.expression == .hyperbolicCosine(.symbol(cosh.y)))
    #expect(sinh.evaluate(xValue: 1, yValue: 0) == .value(Foundation.sinh(1)))
    #expect(cosh.evaluate(xValue: 0, yValue: 1) == .value(Foundation.cosh(1)))
}

@Test func hyperbolicSineAndCosineReachAllFourSpaceExpressionRoutes() throws {
    let explicit = try SpaceSurfaceExpressionParser.parse("sinh(x) + cosh(y)")
    #expect(explicit.evaluate(xValue: 1, yValue: 0) == .value(Foundation.sinh(1) + 1))
    let explicitMesh = try SpaceSurfaceSampler().sample(
        explicit, xDomain: -1...1, yDomain: -1...1, subdivisions: 2
    )
    #expect(explicitMesh.vertices.count == 9)

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "sinh(t)", y: "cosh(t)", z: "0")
    guard case .point(let curvePoint) = curve.evaluate(parameterValue: 1) else {
        Issue.record("Expected a finite hyperbolic curve point.")
        return
    }
    #expect(curvePoint.x == Foundation.sinh(1))
    #expect(curvePoint.y == Foundation.cosh(1))

    let parametric = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "sinh(u) + cosh(v)")
    guard case .point(let surfacePoint) = parametric.evaluate(uValue: 1, vValue: 0) else {
        Issue.record("Expected a finite hyperbolic parametric-surface point.")
        return
    }
    #expect(surfacePoint.z == Foundation.sinh(1) + 1)

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("x + sinh(y) + cosh(z)")
    #expect(implicit.evaluate(xValue: 1, yValue: 0, zValue: 0) == .value(2))
}

@Test func everyResampleHasANewRenderRevisionWithoutChangingDefinitionIdentity() throws {
    let definitionID = UUID()

    let explicitOne = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x"), xDomain: -1...1, yDomain: -1...1,
        subdivisions: 2, identity: definitionID
    )
    let explicitTwo = try SpaceSurfaceSampler().sample(
        SpaceSurfaceExpressionParser.parse("x + 1"), xDomain: -1...1, yDomain: -1...1,
        subdivisions: 2, identity: definitionID
    )
    #expect(explicitOne.identity == explicitTwo.identity)
    #expect(explicitOne.renderRevision != explicitTwo.renderRevision)
    #expect(explicitOne.vertices != explicitTwo.vertices)

    let curveOne = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0"),
        parameterRange: -1...1, subdivisions: 2, identity: definitionID
    )
    let curveTwo = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "t"),
        parameterRange: -1...1, subdivisions: 2, identity: definitionID
    )
    #expect(curveOne.identity == curveTwo.identity)
    #expect(curveOne.renderRevision != curveTwo.renderRevision)
    #expect(curveOne.vertices != curveTwo.vertices)

    let parametricOne = try SpaceParametricSurfaceSampler().sample(
        SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0"),
        uRange: -1...1, vRange: -1...1, subdivisions: 2, identity: definitionID
    )
    let parametricTwo = try SpaceParametricSurfaceSampler().sample(
        SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "u"),
        uRange: -1...1, vRange: -1...1, subdivisions: 2, identity: definitionID
    )
    #expect(parametricOne.identity == parametricTwo.identity)
    #expect(parametricOne.renderRevision != parametricTwo.renderRevision)
    #expect(parametricOne.vertices != parametricTwo.vertices)

    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let implicitOne = try SpaceImplicitSurfaceSampler().sample(
        SpaceImplicitSurfaceExpressionParser.parse("x"), domain: domain,
        subdivisions: 8, identity: definitionID
    )
    let implicitTwo = try SpaceImplicitSurfaceSampler().sample(
        SpaceImplicitSurfaceExpressionParser.parse("z"), domain: domain,
        subdivisions: 8, identity: definitionID
    )
    #expect(implicitOne.identity == implicitTwo.identity)
    #expect(implicitOne.renderRevision != implicitTwo.renderRevision)
}

@Test func implicitSurfaceLeavesCellsOpenAroundUndefinedSamples() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("1 / x + z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)

    #expect(mesh.omittedGridPoints > 0)
    #expect(mesh.skippedCells > 0)
    #expect(mesh.triangleIndices.count.isMultiple(of: 3))
}

@Test func implicitSurfaceWithNoZeroSetProducesAnEmptyCandidate() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("1")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)

    #expect(mesh.vertices.isEmpty)
    #expect(mesh.triangleIndices.isEmpty)
}

@Test func implicitSurfaceRejectsInvalidDomainAndGridResolution() throws {
    #expect(throws: SpaceImplicitSurfaceSamplingError.invalidDomain) {
        try SpaceImplicitSurfaceDomain(x: 1...1, y: -1...1, z: -1...1)
    }
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("x + y + z")
    #expect(throws: SpaceImplicitSurfaceSamplingError.invalidResolution) {
        try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 7)
    }
}

@Test func implicitSurfaceCollectionSelectsTogglesAndRemovesLayersWithinItsLimit() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    var collection = SpaceImplicitSurfaceCollection()
    var firstID: UUID?

    for index in 0..<SpaceImplicitSurfaceCollection.maximumLayerCount {
        let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
        let id = try collection.add(definition: definition, mesh: mesh)
        if index == 0 { firstID = id }
        #expect(collection.selectedLayerID == id)
        #expect(collection.layers.last?.paletteIndex == index % SpaceImplicitSurfaceCollection.displayPaletteNames.count)
    }
    #expect(collection.layers.count == SpaceImplicitSurfaceCollection.maximumLayerCount)
    #expect(collection.visibleTriangleCount == collection.layers.reduce(0) { $0 + $1.mesh.triangleCount })
    #expect(throws: SpaceImplicitSurfaceCollectionError.layerLimitReached) {
        let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
        try collection.add(definition: definition, mesh: mesh)
    }

    let requiredFirstID = try #require(firstID)
    let didSelect = collection.select(requiredFirstID)
    #expect(didSelect)
    #expect(collection.selectedLayerID == requiredFirstID)
    let didHide = collection.setVisible(false, for: requiredFirstID)
    #expect(didHide)
    #expect(!collection.visibleLayers.contains(where: { $0.id == requiredFirstID }))
    #expect(collection.visibleTriangleCount == collection.visibleLayers.reduce(0) { $0 + $1.mesh.triangleCount })
    let didRemove = collection.remove(requiredFirstID)
    #expect(didRemove)
    #expect(collection.selectedLayerID == collection.layers.last?.id)
    collection.removeAll()
    #expect(collection.layers.isEmpty)
    #expect(collection.selectedLayerID == nil)
}

@Test func implicitSurfaceCollectionRejectsDuplicateLayerIdentity() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let mesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
    var collection = SpaceImplicitSurfaceCollection()

    let layerID = try collection.add(definition: definition, mesh: mesh)
    #expect(layerID == mesh.identity)
    #expect(throws: SpaceImplicitSurfaceCollectionError.duplicateLayerIdentity) {
        try collection.add(definition: definition, mesh: mesh)
    }
    #expect(collection.layers.count == 1)
    #expect(collection.selectedLayerID == layerID)
}

@Test func implicitSurfaceCollectionRejectsMeshFromAnotherDefinitionWithoutMutation() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let otherDefinition = try SpaceImplicitSurfaceExpressionParser.parse("x + y + z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let mesh = try SpaceImplicitSurfaceSampler().sample(otherDefinition, domain: domain, subdivisions: 8)
    var collection = SpaceImplicitSurfaceCollection()

    #expect(throws: SpaceImplicitSurfaceCollectionError.definitionMismatch) {
        try collection.add(definition: definition, mesh: mesh)
    }
    #expect(collection.layers.isEmpty)
    #expect(collection.selectedLayerID == nil)

    #expect(throws: SpaceImplicitSurfaceDocumentError.invalidCollection) {
        try collection.restore(
            id: mesh.identity,
            definition: definition,
            mesh: mesh,
            paletteIndex: 0,
            isVisible: true
        )
    }
    #expect(collection.layers.isEmpty)
    #expect(collection.selectedLayerID == nil)
}

@Test func implicitSurfaceCollectionRejectsMeshIdentityMismatchWithoutMutation() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    let meshIdentity = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
    let invalidLayerID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
    let mesh = try SpaceImplicitSurfaceSampler().sample(
        definition, domain: domain, subdivisions: 8, identity: meshIdentity
    )
    var collection = SpaceImplicitSurfaceCollection()

    #expect(throws: SpaceImplicitSurfaceDocumentError.invalidCollection) {
        try collection.restore(
            id: invalidLayerID,
            definition: definition,
            mesh: mesh,
            paletteIndex: 0,
            isVisible: true
        )
    }
    #expect(collection.layers.isEmpty)
    #expect(collection.selectedLayerID == nil)
}

@Test func implicitSurfacePaletteChangesOnlyTheRequestedLayerStyle() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("z")
    let domain = try SpaceImplicitSurfaceDomain(x: -1...1, y: -1...1, z: -1...1)
    var collection = SpaceImplicitSurfaceCollection()
    let firstMesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
    let firstID = try collection.add(definition: definition, mesh: firstMesh)
    let secondMesh = try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
    let secondID = try collection.add(definition: definition, mesh: secondMesh)
    let selectedID = collection.selectedLayerID

    let didChangePalette = collection.setPaletteIndex(3, for: firstID)
    let rejectedInvalidPalette = !collection.setPaletteIndex(99, for: firstID)
    let rejectedMissingLayer = !collection.setPaletteIndex(2, for: UUID())
    #expect(didChangePalette)
    #expect(rejectedInvalidPalette)
    #expect(rejectedMissingLayer)
    #expect(collection.layers.first(where: { $0.id == firstID })?.paletteIndex == 3)
    #expect(collection.layers.first(where: { $0.id == firstID })?.mesh.identity == firstMesh.identity)
    #expect(collection.layers.first(where: { $0.id == secondID })?.paletteIndex == 1)
    #expect(collection.selectedLayerID == selectedID)
}

@Test func implicitSurfaceDocumentRoundTripsAuthoredLayersAndRejectsInvalidIdentityState() throws {
    let formula = try SpaceImplicitSurfaceExpressionParser.parse("x^2 + y^2 + z^2 - 1").formula
    let domain = try SpaceImplicitSurfaceDomain(x: -2...2, y: -3...3, z: -4...4)
    let id = UUID()
    let layer = try SpaceImplicitSurfaceLayerDefinition(
        id: id, formula: formula, domain: domain, subdivisions: 32, paletteIndex: 4, isVisible: false
    )
    let document = try SpaceImplicitSurfaceDocument(layers: [layer], selectedLayerID: id)
    let data = try JSONEncoder().encode(document)
    let restored = try JSONDecoder().decode(SpaceImplicitSurfaceDocument.self, from: data)

    #expect(restored == document)
    #expect(restored.layers[0].domain == domain)
    #expect(throws: SpaceImplicitSurfaceDocumentError.invalidCollection) {
        try SpaceImplicitSurfaceDocument(layers: [layer, layer], selectedLayerID: UUID())
    }
    #expect(throws: SpaceImplicitSurfaceDocumentError.invalidLayerSettings) {
        try SpaceImplicitSurfaceLayerDefinition(
            id: UUID(), formula: formula, domain: domain, subdivisions: 7, paletteIndex: -1, isVisible: true
        )
    }
    let precisionLimitedDomain = try SpaceImplicitSurfaceDomain(
        x: 1e16...(1e16 + 2), y: -1...1, z: -1...1
    )
    #expect(throws: SpaceImplicitSurfaceDocumentError.invalidLayerSettings) {
        try SpaceImplicitSurfaceLayerDefinition(
            id: UUID(), formula: formula, domain: precisionLimitedDomain,
            subdivisions: 48, paletteIndex: 0, isVisible: true
        )
    }
}

@Test func parametricCurveDocumentRoundTripsTypedFormulaAndRange() throws {
    let definition = try SpaceParametricCurveExpressionParser.parse(x: "cos(t)", y: "sin(t)", z: "t / 4")
    let document = try SpaceParametricCurveDocument(
        id: UUID(), xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
        parameterLowerFormula: SpaceFormulaRealParser.parseFormula("-2 * pi"),
        parameterUpperFormula: SpaceFormulaRealParser.parseFormula("2 * pi"), subdivisions: 400
    )
    let restored = try JSONDecoder().decode(SpaceParametricCurveDocument.self, from: JSONEncoder().encode(document))

    #expect(restored == document)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(restored.parameterLowerFormula) == -2 * Double.pi)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(restored.parameterUpperFormula) == 2 * Double.pi)
    let mesh = try SpaceParametricCurveSampler().sample(
        SpaceParametricCurveExpressionParser.parse(
            xFormula: restored.xFormula, yFormula: restored.yFormula, zFormula: restored.zFormula
        ),
        parameterRange: -2 * Double.pi...2 * Double.pi,
        subdivisions: restored.subdivisions,
        identity: restored.id
    )
    #expect(mesh.identity == restored.id)
    #expect(throws: SpaceParametricCurveDocumentError.invalidResolution) {
        try SpaceParametricCurveDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            parameterLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            parameterUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 0
        )
    }
    #expect(throws: SpaceParametricCurveDocumentError.invalidDomain) {
        try SpaceParametricCurveDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            parameterLowerFormula: SpaceFormulaRealParser.parseFormula("2"),
            parameterUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 400
        )
    }
    #expect(throws: SpaceParametricCurveDocumentError.invalidDomain) {
        try SpaceParametricCurveDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            parameterLowerFormula: SpaceFormulaRealParser.parseFormula("10000000000000000"),
            parameterUpperFormula: SpaceFormulaRealParser.parseFormula("10000000000000002"),
            subdivisions: 400
        )
    }
}

@Test func parametricSurfaceDocumentRoundTripsTwoParameterDomains() throws {
    let definition = try SpaceParametricSurfaceExpressionParser.parse(
        x: "cos(u) * cos(v)", y: "sin(u) * cos(v)", z: "sin(v)"
    )
    let document = try SpaceParametricSurfaceDocument(
        id: UUID(), xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
        uLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
        uUpperFormula: SpaceFormulaRealParser.parseFormula("2 * pi"),
        vLowerFormula: SpaceFormulaRealParser.parseFormula("-pi / 2"),
        vUpperFormula: SpaceFormulaRealParser.parseFormula("pi / 2"), subdivisions: 60
    )
    let restored = try JSONDecoder().decode(SpaceParametricSurfaceDocument.self, from: JSONEncoder().encode(document))

    #expect(restored == document)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(restored.uUpperFormula) == 2 * Double.pi)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(restored.vLowerFormula) == -Double.pi / 2)
    let restoredExpression = try SpaceParametricSurfaceExpressionParser.parse(
        xFormula: restored.xFormula, yFormula: restored.yFormula, zFormula: restored.zFormula
    )
    let mesh = try SpaceParametricSurfaceSampler().sample(
        restoredExpression,
        uRange: 0...2 * Double.pi,
        vRange: -Double.pi / 2...Double.pi / 2,
        subdivisions: restored.subdivisions,
        identity: restored.id
    )
    #expect(mesh.identity == restored.id)
    #expect(mesh.triangleCount > 0)
    #expect(throws: SpaceParametricSurfaceDocumentError.invalidDomain) {
        try SpaceParametricSurfaceDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            uLowerFormula: SpaceFormulaRealParser.parseFormula("2"),
            uUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
            vLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            vUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 60
        )
    }
    #expect(throws: SpaceParametricSurfaceDocumentError.invalidResolution) {
        try SpaceParametricSurfaceDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            uLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            uUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
            vLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            vUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 1
        )
    }
    #expect(throws: SpaceParametricSurfaceDocumentError.invalidDomain) {
        try SpaceParametricSurfaceDocument(
            xFormula: definition.xFormula, yFormula: definition.yFormula, zFormula: definition.zFormula,
            uLowerFormula: SpaceFormulaRealParser.parseFormula("10000000000000000"),
            uUpperFormula: SpaceFormulaRealParser.parseFormula("10000000000000002"),
            vLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            vUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 40
        )
    }
}

@Test func parsesThroughFormulaAndPreservesOperatorPrecedence() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("-x^2 + 3 * y")

    #expect(parsed.expression == .binary(
        .add,
        .unary(.negate, .binary(.power, .symbol(parsed.x), try exact("2"))),
        .binary(.multiply, try exact("3"), .symbol(parsed.y))
    ))

    let compact = try SpaceSurfaceExpressionParser.parse("x^2 + y^2")
    #expect(compact.formula.content == [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
        .typedOperation(.add),
        .superscript(base: [.symbol("y")], script: [.number("2")]),
    ])
}

@Test func exactSpatialCoordinateParserPreservesSignedDecimalValues() throws {
    #expect(try SpaceExactCoordinateParser.parse("-1.25") == ExactNumber(numerator: -5, denominator: 4))
    #expect(try SpaceExactCoordinateParser.parse("+2.5") == ExactNumber(numerator: 5, denominator: 2))
    #expect(try SpaceExactCoordinateParser.parse("0") == ExactNumber(numerator: 0))
}

@Test func exactSpatialCoordinateParserRejectsExpressionsAndExponentNotation() {
    #expect(throws: SpaceExactCoordinateParser.ParseError.invalidDecimal("pi")) {
        _ = try SpaceExactCoordinateParser.parse("pi")
    }
    #expect(throws: SpaceExactCoordinateParser.ParseError.invalidDecimal("1e3")) {
        _ = try SpaceExactCoordinateParser.parse("1e3")
    }
    #expect(throws: SpaceExactCoordinateParser.ParseError.invalidDecimal("1.")) {
        _ = try SpaceExactCoordinateParser.parse("1.")
    }
}

@Test func structuredFormulaIsInterpretedDirectlyByTheSurfacePipeline() throws {
    let formula = try Formula(content: [
        .superscript(base: [.symbol("x")], script: [.number("2")]),
        .typedOperation(.add),
        .fraction(numerator: [.symbol("y")], denominator: [.number("2")]),
    ])

    let parsed = try SpaceSurfaceExpressionParser.parse(formula, sourceText: "x² + y/2")

    #expect(parsed.sourceText == "x² + y/2")
    #expect(parsed.expression == .binary(
        .add,
        .binary(.power, .symbol(parsed.x), try exact("2")),
        .binary(.divide, .symbol(parsed.y), try exact("2"))
    ))
    #expect(parsed.evaluate(xValue: 3, yValue: 4) == .value(11))
}

@Test func structuredFormulaSupportsRepeatedTermsFromKeyboardAuthoring() throws {
    let square: [FormulaNode] = [.superscript(base: [.symbol("x")], script: [.number("2")])]
    let formula = try Formula(content: [
        .group(delimiter: .parentheses, content: square),
        .typedOperation(.add),
        .group(delimiter: .parentheses, content: [.superscript(base: [.symbol("y")], script: [.number("2")])]),
        .typedOperation(.add),
        .symbol("x"),
    ])

    let parsed = try SpaceSurfaceExpressionParser.parse(formula)

    #expect(parsed.evaluate(xValue: 2, yValue: 3) == .value(15))
}

@Test func formulaUIKeyboardInputCanFeedAValidSurfaceFormula() throws {
    let initial = try SpaceSurfaceExpressionParser.parse("x^2 + y^2").formula
    let caret = try initial.position(at: FormulaAddress(location: .sequenceGap(initial.content.count)))
    var session = try AuthoringSession(
        acceptedFormula: initial,
        selection: .caret(caret),
        sessionIdentity: AuthoringSessionIdentity(rawValue: "space-surface-test"),
        objectIdentity: AuthoringObjectIdentity(rawValue: "surface-expression"),
        shortcutPolicy: .shortcutPriority
    )

    func apply(_ event: FormulaAuthoringInputEvent, to session: inout AuthoringSession) throws {
        switch try session.handle(event) {
        case .proposal(let proposal, let retry):
            let result = try session.acceptedFormula.apply(proposal.edit)
            _ = session.receive(.accepted(identity: proposal.identity, sourceBasis: proposal.sourceBasis, result: result))
            if let retry { try apply(retry, to: &session) }
        case .preview, .compositionPreview, .compositionCleared, .runCleared, .selectionChanged, .noChange,
             .unhandled, .backpressured, .sessionClosed:
            break
        }
    }

    try apply(.boundary(.space), to: &session)
    try apply(.explicitVirtualKey(.insertTypedOperation(.add)), to: &session)
    try apply(.boundary(.space), to: &session)
    try apply(.typedGrapheme("x"), to: &session)
    try apply(.boundary(.explicitCommit), to: &session)
    let parsed = try SpaceSurfaceExpressionParser.parse(session.acceptedFormula)
    #expect(parsed.evaluate(xValue: 2, yValue: 3) == .value(15))
}

@Test func parsesUnarySignsNegativeExponentsAndRightAssociativePowers() throws {
    let positive = try SpaceSurfaceExpressionParser.parse("+x")
    #expect(positive.expression == .unary(.positive, .symbol(positive.x)))

    let negativeExponent = try SpaceSurfaceExpressionParser.parse("x^-2")
    #expect(negativeExponent.expression == .binary(
        .power,
        .symbol(negativeExponent.x),
        .unary(.negate, try exact("2"))
    ))

    let rightAssociativePower = try SpaceSurfaceExpressionParser.parse("x^2^3")
    #expect(rightAssociativePower.expression == .binary(
        .power,
        .symbol(rightAssociativePower.x),
        .binary(.power, try exact("2"), try exact("3"))
    ))
}

@Test func parsesParenthesesAndBuiltInFunctions() throws {
    let parsed = try SpaceSurfaceExpressionParser.parse("sqrt((x + 1)^2) + sin(pi * y)")
    #expect(parsed.formula.content.count == 3)
    #expect(parsed.sourceText == "sqrt((x + 1)^2) + sin(pi * y)")
}

@Test func tangentFlowsThroughAllSpaceExpressionRoutesAndSampling() throws {
    let explicit = try SpaceSurfaceExpressionParser.parse("tan(x) + y")
    guard case .value(let explicitValue) = explicit.evaluate(xValue: Double.pi / 4, yValue: 2) else {
        Issue.record("Expected a finite explicit tangent value.")
        return
    }
    #expect(abs(explicitValue - 3) < 1e-12)
    let explicitMesh = try SpaceSurfaceSampler().sample(
        explicit, xDomain: 0...(Double.pi / 4), yDomain: 0...1, subdivisions: 2
    )
    #expect(explicitMesh.vertices.count == 9)

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "tan(t)", y: "0", z: "0")
    guard case .point(let curvePoint) = curve.evaluate(parameterValue: Double.pi / 4) else {
        Issue.record("Expected a finite tangent curve point.")
        return
    }
    #expect(abs(curvePoint.x - 1) < 1e-12)

    let parametric = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "tan(u) + v")
    guard case .point(let surfacePoint) = parametric.evaluate(uValue: Double.pi / 4, vValue: 2) else {
        Issue.record("Expected a finite parametric tangent point.")
        return
    }
    #expect(abs(surfacePoint.z - 3) < 1e-12)

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("x + tan(y) + z")
    guard case .value(let implicitValue) = implicit.evaluate(xValue: 1, yValue: Double.pi / 4, zValue: 1) else {
        Issue.record("Expected a finite implicit tangent value.")
        return
    }
    #expect(abs(implicitValue - 3) < 1e-12)
}

@Test func exponentialFlowsThroughAllSpaceExpressionRoutesAndSampling() throws {
    let explicit = try SpaceSurfaceExpressionParser.parse("exp(x) + y")
    #expect(explicit.evaluate(xValue: 0, yValue: 2) == .value(3))
    let explicitMesh = try SpaceSurfaceSampler().sample(
        explicit, xDomain: -1...1, yDomain: 0...1, subdivisions: 2
    )
    #expect(explicitMesh.vertices.count == 9)

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "exp(t)", y: "0", z: "0")
    guard case .point(let curvePoint) = curve.evaluate(parameterValue: 0) else {
        Issue.record("Expected a finite exponential curve point.")
        return
    }
    #expect(curvePoint.x == 1)

    let parametric = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "exp(u) + v")
    guard case .point(let surfacePoint) = parametric.evaluate(uValue: 0, vValue: 2) else {
        Issue.record("Expected a finite exponential parametric point.")
        return
    }
    #expect(surfacePoint.z == 3)

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("x + exp(y) + z")
    #expect(implicit.evaluate(xValue: 1, yValue: 0, zValue: 1) == .value(3))
}

@Test func naturalLogarithmFlowsThroughAllSpaceExpressionRoutesAndDomainFailures() throws {
    let explicit = try SpaceSurfaceExpressionParser.parse("ln(x) + y")
    #expect(explicit.evaluate(xValue: 1, yValue: 2) == .value(2))
    #expect(explicit.evaluate(xValue: 0, yValue: 2) == .undefined(.nonPositiveNaturalLogarithm))
    let mesh = try SpaceSurfaceSampler().sample(explicit, xDomain: 1...2, yDomain: 0...1, subdivisions: 2)
    #expect(mesh.vertices.count == 9)

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "ln(t + 2)", y: "0", z: "0")
    guard case .point(let curvePoint) = curve.evaluate(parameterValue: 0) else {
        Issue.record("Expected ln(2) to produce a finite curve point.")
        return
    }
    #expect(abs(curvePoint.x - Foundation.log(2)) < 1e-12)
    let invalidCurve = try SpaceParametricCurveExpressionParser.parse(x: "ln(t)", y: "0", z: "0")
    #expect(invalidCurve.evaluate(parameterValue: 0) == .componentFailure(.x, .undefined(.nonPositiveNaturalLogarithm)))

    let parametric = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "ln(u + 2)")
    guard case .point(let surfacePoint) = parametric.evaluate(uValue: 0, vValue: 1) else {
        Issue.record("Expected the parametric natural-logarithm component to evaluate.")
        return
    }
    #expect(abs(surfacePoint.z - Foundation.log(2)) < 1e-12)

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("ln(x) + y + z")
    #expect(implicit.evaluate(xValue: 1, yValue: 2, zValue: 3) == .value(5))
    #expect(implicit.evaluate(xValue: -1, yValue: 2, zValue: 3) == .undefined(.nonPositiveNaturalLogarithm))
}

@Test func absoluteValueFlowsThroughAllSpaceExpressionRoutes() throws {
    let explicit = try SpaceSurfaceExpressionParser.parse("abs(x) + y")
    #expect(explicit.evaluate(xValue: -2, yValue: 1) == .value(3))
    let mesh = try SpaceSurfaceSampler().sample(explicit, xDomain: -1...1, yDomain: 0...1, subdivisions: 2)
    #expect(mesh.vertices.count == 9)
    #expect(mesh.omittedGridPoints == 0)

    let curve = try SpaceParametricCurveExpressionParser.parse(x: "abs(t)", y: "t", z: "0")
    guard case .point(let curvePoint) = curve.evaluate(parameterValue: -2) else {
        Issue.record("Expected an absolute-value curve point.")
        return
    }
    #expect(curvePoint.x == 2)

    let parametric = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "abs(u - v)")
    guard case .point(let surfacePoint) = parametric.evaluate(uValue: 1, vValue: 3) else {
        Issue.record("Expected an absolute-value parametric surface point.")
        return
    }
    #expect(surfacePoint.z == 2)

    let implicit = try SpaceImplicitSurfaceExpressionParser.parse("abs(x) + y + z")
    #expect(implicit.evaluate(xValue: -2, yValue: 1, zValue: 3) == .value(6))
}

@Test func evaluatesAnExplicitSurfaceAtARequestedPoint() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x^2 + y^2")
    #expect(definition.evaluate(xValue: 3, yValue: 4) == .value(25))
    #expect(definition.evaluate(xValue: 0, yValue: 0) == .value(0))
    #expect(definition.evaluate(xValue: .infinity, yValue: 4) == .numericalFailure)

    let asymmetric = try SpaceSurfaceExpressionParser.parse("x + 2 * y")
    #expect(asymmetric.evaluate(xValue: 3, yValue: 4) == .value(11))
    #expect(asymmetric.evaluate(xValue: 3, yValue: 0) == .value(3))

    let partial = try SpaceSurfaceExpressionParser.parse("sqrt(x) + y")
    #expect(partial.evaluate(xValue: -1, yValue: 0) == .undefined(.negativeSquareRoot))
}

@Test func samplesAThreeDimensionalParametricCurveAtSharedParameters() throws {
    let curve = try SpaceParametricCurveExpressionParser.parse(x: "cos(t)", y: "sin(t)", z: "t")
    let mesh = try SpaceParametricCurveSampler().sample(
        curve,
        parameterRange: -Double.pi...Double.pi,
        subdivisions: 4
    )

    #expect(mesh.vertices.count == 5)
    #expect(mesh.segmentCount == 4)
    #expect(mesh.omittedSamples == 0)
    #expect(abs(mesh.vertices[2].x - 1) < 1e-12)
    #expect(abs(mesh.vertices[2].y) < 1e-12)
    #expect(abs(mesh.vertices[2].z) < 1e-12)
}

@Test func rejectsCurveRangesBelowParameterPrecision() throws {
    let curve = try SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0")
    let lower = 1e16
    let upper = lower + 2

    #expect(throws: SpaceParametricCurveSamplingError.insufficientParameterPrecision) {
        try SpaceParametricCurveSampler().sample(
            curve,
            parameterRange: lower...upper,
            subdivisions: 400
        )
    }
    #expect(SpaceParametricCurveSamplingError.insufficientParameterPrecision.description
        == "The parameter range is too narrow for the sampling resolution.")
}

@Test func parametricSamplersUseExactParameterRangeEndpoints() throws {
    let lower = -85_054.8435973135
    let upper = 353_512.5541854555
    let curve = try SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0")
    let curveMesh = try SpaceParametricCurveSampler().sample(
        curve,
        parameterRange: lower...upper,
        subdivisions: 20
    )
    #expect(curveMesh.vertices.first?.x == lower)
    #expect(curveMesh.vertices.last?.x == upper)

    let surface = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0")
    let surfaceMesh = try SpaceParametricSurfaceSampler().sample(
        surface,
        uRange: lower...upper,
        vRange: -3.7...9.1,
        subdivisions: 20
    )
    #expect(surfaceMesh.vertices[0].x == lower)
    #expect(surfaceMesh.vertices[20].x == upper)
    #expect(surfaceMesh.vertices[0].y == -3.7)
    #expect(surfaceMesh.vertices[20 * 21].y == 9.1)
}

@Test func parametricCurveSamplingDoesNotBridgeUndefinedSamples() throws {
    let curve = try SpaceParametricCurveExpressionParser.parse(x: "1 / t", y: "0", z: "0")
    let mesh = try SpaceParametricCurveSampler().sample(curve, parameterRange: -1...1, subdivisions: 2)

    #expect(mesh.vertices.count == 2)
    #expect(mesh.omittedSamples == 1)
    #expect(mesh.segmentCount == 0)
}

@Test func surfaceSamplingDistinguishesUndefinedValuesFromNumericalFailure() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("exp(x)")
    #expect(throws: SpaceSurfaceSamplingError.evaluationFailure(.numericalFailure)) {
        try SpaceSurfaceSampler().sample(
            definition,
            xDomain: 0...1_000,
            yDomain: 0...1,
            subdivisions: 2
        )
    }

    let partial = try SpaceSurfaceExpressionParser.parse("sqrt(x)")
    let mesh = try SpaceSurfaceSampler().sample(
        partial,
        xDomain: -1...1,
        yDomain: 0...1,
        subdivisions: 2
    )
    #expect(mesh.omittedGridPoints == 3)
}

@Test func surfaceSamplingRejectsEvaluatorBudgetExhaustion() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x + y")
    let evaluator = RealScalarEvaluator(budget: RealScalarEvaluationBudget(maximumNodeVisits: 1))
    #expect(throws: SpaceSurfaceSamplingError.evaluationFailure(.budgetExceeded)) {
        try SpaceSurfaceSampler(evaluator: evaluator).sample(
            definition,
            xDomain: 0...1,
            yDomain: 0...1,
            subdivisions: 2
        )
    }
}

@Test func curveSamplingFailsInsteadOfOmittingNumericalFailures() throws {
    let definition = try SpaceParametricCurveExpressionParser.parse(x: "exp(t)", y: "0", z: "0")
    #expect(throws: SpaceParametricCurveSamplingError.evaluationFailure(.numericalFailure)) {
        try SpaceParametricCurveSampler().sample(definition, parameterRange: 0...1_000, subdivisions: 2)
    }
}

@Test func parametricSurfaceSamplingFailsInsteadOfOmittingNumericalFailures() throws {
    let definition = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "exp(u)")
    #expect(throws: SpaceParametricSurfaceSamplingError.evaluationFailure(.numericalFailure)) {
        try SpaceParametricSurfaceSampler().sample(
            definition,
            uRange: 0...1_000,
            vRange: 0...1,
            subdivisions: 2
        )
    }
}

@Test func implicitSurfaceSamplingFailsInsteadOfOmittingNumericalFailures() throws {
    let definition = try SpaceImplicitSurfaceExpressionParser.parse("exp(x) - 1")
    let domain = try SpaceImplicitSurfaceDomain(x: 0...1_000, y: 0...1, z: 0...1)
    #expect(throws: SpaceImplicitSurfaceSamplingError.evaluationFailure(.numericalFailure)) {
        try SpaceImplicitSurfaceSampler().sample(definition, domain: domain, subdivisions: 8)
    }
}

@Test func evaluatesParametricCurveCoordinatesAtRequestedParameterValue() throws {
    let curve = try SpaceParametricCurveExpressionParser.parse(x: "cos(t)", y: "sin(t)", z: "t / 4")
    guard case .point(let point) = curve.evaluate(parameterValue: Double.pi / 2) else {
        Issue.record("Expected a finite point on the helix.")
        return
    }
    #expect(abs(point.x) < 1e-12)
    #expect(abs(point.y - 1) < 1e-12)
    #expect(abs(point.z - Double.pi / 8) < 1e-12)
    #expect(curve.evaluate(parameterValue: .infinity) == .invalidParameter)

    let partial = try SpaceParametricCurveExpressionParser.parse(x: "sqrt(t)", y: "0", z: "0")
    #expect(partial.evaluate(parameterValue: -1) == .componentFailure(.x, .undefined(.negativeSquareRoot)))
}

@Test func rejectsUnsupportedCharactersAndUnknownSymbols() throws {
    #expect(throws: SpaceSurfaceExpressionError.self) {
        try SpaceSurfaceExpressionParser.parse("x @ y")
    }
    #expect(throws: SpaceSurfaceExpressionError.self) {
        try SpaceSurfaceExpressionParser.parse("z + 1")
    }
}

@Test func formulaDiagnosticsAreReadableAndHideInternalErrorNames() throws {
    do {
        _ = try SpaceSurfaceExpressionParser.parse("u + x")
        Issue.record("Expected an unresolved-symbol diagnostic.")
    } catch let error as SpaceSurfaceExpressionError {
        #expect(error.description.contains("Unknown symbol ‘u’"))
        #expect(!error.description.contains("unresolvedSymbol"))
    }

    let deeplyNested = String(repeating: "sin(", count: 40) + "x" + String(repeating: ")", count: 40)
    do {
        _ = try SpaceSurfaceExpressionParser.parse(deeplyNested)
        Issue.record("Expected the Formula structural-depth limit to reject this expression.")
    } catch let error as SpaceSurfaceExpressionError {
        #expect(error.description.contains("too complex to interpret"))
        #expect(!error.description.contains("resourceLimitExceeded"))
    }

    let parserOverflowDepth = String(repeating: "(", count: 10_000) + "x"
        + String(repeating: ")", count: 10_000)
    #expect(throws: SpaceSurfaceExpressionError.unsupportedFormula(
        "The expression is too complex to interpret."
    )) {
        try SpaceSurfaceExpressionParser.parse(parserOverflowDepth)
    }

    let oversized = String(repeating: "x+", count: 40_000) + "x"
    #expect(throws: SpaceSurfaceExpressionError.unsupportedFormula(
        "The expression is too complex to interpret."
    )) {
        try SpaceSurfaceExpressionParser.parse(oversized)
    }
}

@Test func samplesAParaboloidIntoFiniteTriangles() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x^2 + y^2")
    let mesh = try SpaceSurfaceSampler().sample(definition, domain: -1...1, subdivisions: 2)

    #expect(mesh.gridSideLength == 3)
    #expect(mesh.vertices.count == 9)
    #expect(mesh.triangleCount == 8)
    #expect(mesh.omittedGridPoints == 0)
    #expect(mesh.vertices[4] == SpacePoint3D(x: 0, y: 0, z: 0))
    #expect(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
}

@Test func samplesAnExplicitSurfaceOverIndependentRectangularDomains() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x + 10 * y")
    let xDomain = -2.0...4.0
    let yDomain = 1.0...3.0

    let mesh = try SpaceSurfaceSampler().sample(
        definition,
        xDomain: xDomain,
        yDomain: yDomain,
        subdivisions: 2
    )

    #expect(mesh.xDomain == xDomain)
    #expect(mesh.yDomain == yDomain)
    #expect(mesh.vertices[0] == SpacePoint3D(x: -2, y: 1, z: 8))
    #expect(mesh.vertices[2] == SpacePoint3D(x: 4, y: 1, z: 14))
    #expect(mesh.vertices[6] == SpacePoint3D(x: -2, y: 3, z: 28))
    #expect(mesh.vertices[8] == SpacePoint3D(x: 4, y: 3, z: 34))
    #expect(mesh.triangleCount == 8)
}

@Test func explicitSurfaceDocumentRestoresFormulaDomainsAndMeshIdentity() throws {
    let formula = try SpaceSurfaceExpressionParser.parse("x^2 + y^2").formula
    let document = try SpaceExplicitSurfaceDocument(
        id: UUID(), formula: formula,
        xLowerFormula: SpaceFormulaRealParser.parseFormula("-pi"),
        xUpperFormula: SpaceFormulaRealParser.parseFormula("pi"),
        yLowerFormula: SpaceFormulaRealParser.parseFormula("-2"),
        yUpperFormula: SpaceFormulaRealParser.parseFormula("2"),
        subdivisions: 40
    )
    let restored = try JSONDecoder().decode(SpaceExplicitSurfaceDocument.self, from: JSONEncoder().encode(document))
    #expect(restored == document)
    let definition = try SpaceSurfaceExpressionParser.parse(restored.formula)
    let mesh = try SpaceSurfaceSampler().sample(
        definition, xDomain: -Double.pi...Double.pi, yDomain: -2...2,
        subdivisions: restored.subdivisions, identity: restored.id
    )
    #expect(mesh.identity == restored.id)
    #expect(mesh.triangleCount > 0)
    #expect(throws: SpaceExplicitSurfaceDocumentError.invalidDomain) {
        try SpaceExplicitSurfaceDocument(
            formula: formula,
            xLowerFormula: SpaceFormulaRealParser.parseFormula("2"),
            xUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
            yLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            yUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 40
        )
    }
    #expect(throws: SpaceExplicitSurfaceDocumentError.invalidDomain) {
        try SpaceExplicitSurfaceDocument(
            formula: formula,
            xLowerFormula: SpaceFormulaRealParser.parseFormula("10000000000000000"),
            xUpperFormula: SpaceFormulaRealParser.parseFormula("10000000000000002"),
            yLowerFormula: SpaceFormulaRealParser.parseFormula("0"),
            yUpperFormula: SpaceFormulaRealParser.parseFormula("1"), subdivisions: 40
        )
    }
}

@Test func undefinedSamplesLeaveMeshHolesInsteadOfBridgingThem() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("sqrt(x) + y")
    let mesh = try SpaceSurfaceSampler().sample(definition, domain: -1...1, subdivisions: 2)

    #expect(mesh.omittedGridPoints == 3)
    #expect(mesh.triangleCount == 4)
    #expect(mesh.vertices.allSatisfy { $0.x >= 0 })
}

@Test func extremeFiniteHeightsReceivePresentationScaleWithoutChangingSamples() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x^100")
    let mesh = try SpaceSurfaceSampler().sample(definition, domain: -8...8, subdivisions: 2)
    let maximumHeight = mesh.vertices.map { abs($0.z) }.max() ?? 0

    #expect(maximumHeight.isFinite)
    #expect(maximumHeight > Double(Float.greatestFiniteMagnitude))
    #expect(mesh.displayHeightScale < 1)
    #expect(abs(maximumHeight * mesh.displayHeightScale - 100) < 1e-10)
    #expect(mesh.vertices.contains { $0.z == maximumHeight })
}

@Test func rejectsUnboundedGridRequests() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x + y")
    #expect(throws: SpaceSurfaceSamplingError.invalidGridResolution) {
        try SpaceSurfaceSampler().sample(definition, domain: -1...1, subdivisions: 257)
    }
    #expect(throws: SpaceSurfaceSamplingError.invalidDomain) {
        try SpaceSurfaceSampler().sample(definition, domain: 1...1)
    }
    #expect(throws: SpaceSurfaceSamplingError.invalidDomain) {
        try SpaceSurfaceSampler().sample(definition, xDomain: 1...1, yDomain: -1...1)
    }
    #expect(throws: SpaceSurfaceSamplingError.invalidDomain) {
        try SpaceSurfaceSampler().sample(definition, xDomain: -1...1, yDomain: -Double.infinity...1)
    }
}

@Test func rejectsDomainsThatCannotRepresentEveryRequestedSample() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x + y")
    let lower = 1e16
    let upper = lower + 2

    #expect(throws: SpaceSurfaceSamplingError.insufficientDomainPrecision) {
        try SpaceSurfaceSampler().sample(
            definition,
            xDomain: lower...upper,
            yDomain: -1...1,
            subdivisions: 20
        )
    }
    #expect(SpaceSurfaceSamplingError.insufficientDomainPrecision.description
        == "The selected domain is too narrow for the grid resolution.")
}

@Test func preservesExactDomainEndpointsAtGridEdges() throws {
    let definition = try SpaceSurfaceExpressionParser.parse("x + y")
    let xDomain = -85_054.8435973135...353_512.5541854555
    let yDomain = -3.7...9.1

    let mesh = try SpaceSurfaceSampler().sample(
        definition,
        xDomain: xDomain,
        yDomain: yDomain,
        subdivisions: 20
    )

    #expect(mesh.vertices[0].x == xDomain.lowerBound)
    #expect(mesh.vertices[20].x == xDomain.upperBound)
    #expect(mesh.vertices[0].y == yDomain.lowerBound)
    #expect(mesh.vertices[20 * 21].y == yDomain.upperBound)
}

@Test func samplesFiniteDomainsWhoseSpanWouldOverflowBinary64() throws {
    let bound = Foundation.pow(2.0, 1023.0)
    let wideRange = (-bound)...bound
    #expect((wideRange.upperBound - wideRange.lowerBound).isInfinite)

    let lowerFormula = try SpaceFormulaRealParser.parseFormula("-(2^1023)")
    let upperFormula = try SpaceFormulaRealParser.parseFormula("2^1023")
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(lowerFormula) == -bound)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant(upperFormula) == bound)
    let explicitFormula = try SpaceSurfaceExpressionParser.parse("x").formula
    let explicitDocument = try SpaceExplicitSurfaceDocument(
        formula: explicitFormula,
        xLowerFormula: lowerFormula,
        xUpperFormula: upperFormula,
        yLowerFormula: SpaceFormulaRealParser.parseFormula("-1"),
        yUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
        subdivisions: 8
    )
    let restoredExplicit = try JSONDecoder().decode(
        SpaceExplicitSurfaceDocument.self, from: JSONEncoder().encode(explicitDocument)
    )
    #expect(restoredExplicit == explicitDocument)
    let restoredXLower = try SpaceFormulaRealParser.parseFiniteConstant(restoredExplicit.xLowerFormula)
    let restoredXUpper = try SpaceFormulaRealParser.parseFiniteConstant(restoredExplicit.xUpperFormula)
    #expect(restoredXLower == wideRange.lowerBound)
    #expect(restoredXUpper == wideRange.upperBound)

    let explicitMesh = try SpaceSurfaceSampler().sample(
        try SpaceSurfaceExpressionParser.parse(restoredExplicit.formula),
        xDomain: restoredXLower...restoredXUpper,
        yDomain: -1...1,
        subdivisions: 8
    )
    let sampledX = Array(explicitMesh.vertices.prefix(9).map(\.x))
    #expect(sampledX.count == 9)
    #expect(sampledX.first == wideRange.lowerBound)
    #expect(sampledX.last == wideRange.upperBound)
    #expect(sampledX[4] == 0)
    #expect(zip(sampledX, sampledX.dropFirst()).allSatisfy { $0.0 < $0.1 })
    #expect(sampledX.allSatisfy { $0.isFinite })
    #expect(explicitMesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(explicitMesh.triangleCount == 128)

    let curveFormulas = (
        try SpaceParametricCurveExpressionParser.parse(x: "t", y: "0", z: "0")
    )
    let curveDocument = try SpaceParametricCurveDocument(
        xFormula: curveFormulas.xFormula,
        yFormula: curveFormulas.yFormula,
        zFormula: curveFormulas.zFormula,
        parameterLowerFormula: lowerFormula,
        parameterUpperFormula: upperFormula,
        subdivisions: 8
    )
    let restoredCurve = try JSONDecoder().decode(
        SpaceParametricCurveDocument.self, from: JSONEncoder().encode(curveDocument)
    )
    #expect(restoredCurve == curveDocument)
    let restoredCurveLower = try SpaceFormulaRealParser.parseFiniteConstant(restoredCurve.parameterLowerFormula)
    let restoredCurveUpper = try SpaceFormulaRealParser.parseFiniteConstant(restoredCurve.parameterUpperFormula)
    let restoredCurveRange = restoredCurveLower...restoredCurveUpper
    let curveMesh = try SpaceParametricCurveSampler().sample(
        curveFormulas, parameterRange: restoredCurveRange,
        subdivisions: 8
    )
    #expect(curveMesh.vertices.count == 9)
    #expect(curveMesh.segmentCount == 8)
    #expect(curveMesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })

    let parametricSurface = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "0")
    let parametricSurfaceDocument = try SpaceParametricSurfaceDocument(
        xFormula: parametricSurface.xFormula,
        yFormula: parametricSurface.yFormula,
        zFormula: parametricSurface.zFormula,
        uLowerFormula: lowerFormula,
        uUpperFormula: upperFormula,
        vLowerFormula: SpaceFormulaRealParser.parseFormula("-1"),
        vUpperFormula: SpaceFormulaRealParser.parseFormula("1"),
        subdivisions: 8
    )
    let restoredParametricSurface = try JSONDecoder().decode(
        SpaceParametricSurfaceDocument.self, from: JSONEncoder().encode(parametricSurfaceDocument)
    )
    #expect(restoredParametricSurface == parametricSurfaceDocument)
    let restoredULower = try SpaceFormulaRealParser.parseFiniteConstant(restoredParametricSurface.uLowerFormula)
    let restoredUUpper = try SpaceFormulaRealParser.parseFiniteConstant(restoredParametricSurface.uUpperFormula)
    let restoredURange = restoredULower...restoredUUpper
    let parametricSurfaceMesh = try SpaceParametricSurfaceSampler().sample(
        parametricSurface,
        uRange: restoredURange,
        vRange: -1...1,
        subdivisions: 8
    )
    #expect(parametricSurfaceMesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    #expect(parametricSurfaceMesh.triangleCount == 128)

    let implicitDefinition = try SpaceImplicitSurfaceExpressionParser.parse("x")
    let implicitDomain = try SpaceImplicitSurfaceDomain(x: wideRange, y: -1...1, z: -1...1)
    let implicitLayer = try SpaceImplicitSurfaceLayerDefinition(
        id: UUID(), formula: implicitDefinition.formula, domain: implicitDomain,
        subdivisions: 8, paletteIndex: 0, isVisible: true
    )
    let restoredImplicitLayer = try JSONDecoder().decode(
        SpaceImplicitSurfaceLayerDefinition.self, from: JSONEncoder().encode(implicitLayer)
    )
    #expect(restoredImplicitLayer == implicitLayer)
    let implicitMesh = try SpaceImplicitSurfaceSampler().sample(
        implicitDefinition, domain: restoredImplicitLayer.domain, subdivisions: restoredImplicitLayer.subdivisions
    )
    #expect(implicitMesh.triangleCount > 0)
    #expect(implicitMesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
}

@Test func parametricSurfaceUsesSharedParameterSymbolsAndSamplesCells() throws {
    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        x: "u", y: "v", z: "u^2 + v^2"
    )
    #expect(surface.u != surface.v)
    #expect(surface.evaluate(uValue: 0.5, vValue: -0.25) == .point(
        SpacePoint3D(x: 0.5, y: -0.25, z: 0.3125)
    ))

    let mesh = try SpaceParametricSurfaceSampler().sample(
        surface, uRange: -1...1, vRange: -1...1, subdivisions: 2
    )
    #expect(mesh.vertices.count == 9)
    #expect(mesh.triangleCount == 8)
    #expect(mesh.omittedParameterSamples == 0)
    #expect(mesh.vertices[4] == SpacePoint3D(x: 0, y: 0, z: 0))
}

@Test func parametricSurfaceLeavesUndefinedParameterCellsOpen() throws {
    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        x: "u", y: "v", z: "sqrt(u)"
    )
    let mesh = try SpaceParametricSurfaceSampler().sample(
        surface, uRange: -1...1, vRange: -1...1, subdivisions: 2
    )
    #expect(mesh.omittedParameterSamples == 3)
    #expect(mesh.triangleCount == 4)
    #expect(mesh.vertices.allSatisfy { $0.x >= 0 })
    #expect(surface.evaluate(uValue: -1, vValue: 0) == .componentFailure(.z, .undefined(.negativeSquareRoot)))
}

@Test func parametricSurfaceRejectsInvalidDomainAndResolution() throws {
    let surface = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "u + v")
    #expect(throws: SpaceParametricSurfaceSamplingError.invalidParameterRange) {
        try SpaceParametricSurfaceSampler().sample(surface, uRange: 1...1, vRange: -1...1)
    }
    #expect(throws: SpaceParametricSurfaceSamplingError.invalidResolution) {
        try SpaceParametricSurfaceSampler().sample(surface, uRange: -1...1, vRange: -2...2, subdivisions: 257)
    }
}

@Test func rejectsParametricSurfaceRangesBelowParameterPrecision() throws {
    let surface = try SpaceParametricSurfaceExpressionParser.parse(x: "u", y: "v", z: "u + v")
    let lower = 1e16
    let upper = lower + 2

    #expect(throws: SpaceParametricSurfaceSamplingError.insufficientParameterPrecision) {
        try SpaceParametricSurfaceSampler().sample(
            surface,
            uRange: lower...upper,
            vRange: -1...1,
            subdivisions: 40
        )
    }
    #expect(SpaceParametricSurfaceSamplingError.insufficientParameterPrecision.description
        == "A parameter range is too narrow for the grid resolution.")
}

@Test func parametricSurfaceSupportsIndependentAngularDomains() throws {
    let surface = try SpaceParametricSurfaceExpressionParser.parse(
        x: "cos(u) * cos(v)", y: "sin(u) * cos(v)", z: "sin(v)"
    )
    let uRange = 0...(2 * Double.pi)
    let vRange = (-Double.pi / 2)...(Double.pi / 2)
    let mesh = try SpaceParametricSurfaceSampler().sample(
        surface, uRange: uRange, vRange: vRange, subdivisions: 8
    )

    #expect(mesh.uRange == uRange)
    #expect(mesh.vRange == vRange)
    #expect(mesh.vertices.count == 81)
    #expect(mesh.triangleCount == 128)
    guard case .point(let northPole) = surface.evaluate(uValue: 0, vValue: Double.pi / 2) else {
        Issue.record("Expected a finite point at the north pole.")
        return
    }
    #expect(abs(northPole.x) < 1e-12)
    #expect(abs(northPole.y) < 1e-12)
    #expect(abs(northPole.z - 1) < 1e-12)
}

@Test func spaceFormulaRealParserEvaluatesFiniteConstantExpressions() throws {
    #expect(try SpaceFormulaRealParser.parseFiniteConstant("2 * pi") == 2 * Double.pi)
    #expect(try SpaceFormulaRealParser.parseFiniteConstant("-pi / 2") == -Double.pi / 2)
    #expect(throws: SpaceSurfaceExpressionError.self) {
        try SpaceFormulaRealParser.parseFiniteConstant("u + 1")
    }
    #expect(throws: SpaceSurfaceExpressionError.self) {
        try SpaceFormulaRealParser.parseFiniteConstant("sqrt(-1)")
    }
    #expect(throws: SpaceSurfaceExpressionError.self) {
        try SpaceFormulaRealParser.parseFiniteConstant("1 / 0")
    }
}
