import Foundation
import Formula
import MathSemantics
import NumericalComputation
import Sampling

/// A three-component surface parameterization over two shared real parameters.
public struct SpaceParametricSurfaceExpression: Sendable {
    public let xFormula: Formula
    public let yFormula: Formula
    public let zFormula: Formula
    public let xExpression: Expr
    public let yExpression: Expr
    public let zExpression: Expr
    public let u: Symbol
    public let v: Symbol
    public let sourceText: String

    /// Evaluates all three components at one finite parameter pair.
    public func evaluate(uValue: Double, vValue: Double) -> SpaceParametricSurfacePointEvaluation {
        evaluate(uValue: uValue, vValue: vValue, using: RealScalarEvaluator())
    }

    func evaluate(
        uValue: Double,
        vValue: Double,
        using evaluator: RealScalarEvaluator
    ) -> SpaceParametricSurfacePointEvaluation {
        guard uValue.isFinite, vValue.isFinite else { return .invalidParameter }
        let bindings = [u: uValue, v: vValue]
        let components: [(SpaceParametricSurfaceCoordinate, RealScalarEvaluation)] = [
            (.x, evaluator.evaluate(xExpression, bindings: bindings)),
            (.y, evaluator.evaluate(yExpression, bindings: bindings)),
            (.z, evaluator.evaluate(zExpression, bindings: bindings)),
        ]
        var values: [Double] = []
        values.reserveCapacity(3)
        for (coordinate, result) in components {
            guard case .value(let value) = result, value.isFinite else {
                return .componentFailure(coordinate, result)
            }
            values.append(value)
        }
        return .point(SpacePoint3D(x: values[0], y: values[1], z: values[2]))
    }

    fileprivate init(
        formulas: (Formula, Formula, Formula),
        expressions: (Expr, Expr, Expr),
        parameters: (Symbol, Symbol),
        sourceText: String
    ) {
        xFormula = formulas.0
        yFormula = formulas.1
        zFormula = formulas.2
        xExpression = expressions.0
        yExpression = expressions.1
        zExpression = expressions.2
        u = parameters.0
        v = parameters.1
        self.sourceText = sourceText
    }
}

/// Identifies a component of a parametric surface.
public enum SpaceParametricSurfaceCoordinate: String, Equatable, Sendable {
    case x
    case y
    case z
}

/// Describes a point evaluation on a parametric surface.
public enum SpaceParametricSurfacePointEvaluation: Equatable, Sendable {
    case point(SpacePoint3D)
    case invalidParameter
    case componentFailure(SpaceParametricSurfaceCoordinate, RealScalarEvaluation)
}

/// Parses three scalar components that share declared parameters `u` and `v`.
public enum SpaceParametricSurfaceExpressionParser {
    public static func parse(x: String, y: String, z: String) throws -> SpaceParametricSurfaceExpression {
        func formula(_ source: String) throws -> Formula {
            var parser = InfixFormulaParser(source: source)
            return try SpaceFormulaDiagnosticDescription.makeFormula(content: parser.parse())
        }
        let normalized = (
            x.trimmingCharacters(in: .whitespacesAndNewlines),
            y.trimmingCharacters(in: .whitespacesAndNewlines),
            z.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return try parse(
            xFormula: formula(x), yFormula: formula(y), zFormula: formula(z),
            sourceText: "(\(normalized.0), \(normalized.1), \(normalized.2))"
        )
    }

    public static func parse(
        xFormula: Formula, yFormula: Formula, zFormula: Formula,
        sourceText: String = "(Formula, Formula, Formula)"
    ) throws -> SpaceParametricSurfaceExpression {
        var scope = SymbolScope()
        let uDeclaration = try scope.addingDeclaration(named: "u")
        scope = uDeclaration.scope
        let vDeclaration = try scope.addingDeclaration(named: "v")
        scope = vDeclaration.scope
        let u = try scope.symbol(for: uDeclaration.declaration)
        let v = try scope.symbol(for: vDeclaration.declaration)

        func interpret(_ formula: Formula) throws -> Expr {
            switch formula.interpret(as: .expression, in: scope) {
            case .expression(let result) where result.isCurrent(for: formula, in: scope):
                return result.expression
            case .failure(let diagnostic):
                throw SpaceSurfaceExpressionError.unsupportedFormula(
                    SpaceFormulaDiagnosticDescription.message(for: diagnostic.reason)
                )
            case .expression, .condition:
                throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a scalar surface coordinate expression.")
            }
        }

        let xExpression = try interpret(xFormula)
        let yExpression = try interpret(yFormula)
        let zExpression = try interpret(zFormula)
        return SpaceParametricSurfaceExpression(
            formulas: (xFormula, yFormula, zFormula),
            expressions: (xExpression, yExpression, zExpression),
            parameters: (u, v),
            sourceText: sourceText
        )
    }
}

/// A saved parametric-surface author definition. The sampled triangle mesh is derived and omitted.
public struct SpaceParametricSurfaceDocument: Equatable, Sendable, Codable {
    public let id: UUID
    public let xFormula: Formula
    public let yFormula: Formula
    public let zFormula: Formula
    public let uLowerFormula: Formula
    public let uUpperFormula: Formula
    public let vLowerFormula: Formula
    public let vUpperFormula: Formula
    public let subdivisions: Int

    public init(
        id: UUID = UUID(), xFormula: Formula, yFormula: Formula, zFormula: Formula,
        uLowerFormula: Formula, uUpperFormula: Formula, vLowerFormula: Formula, vUpperFormula: Formula,
        subdivisions: Int
    ) throws {
        guard (2...256).contains(subdivisions) else {
            throw SpaceParametricSurfaceDocumentError.invalidResolution
        }
        _ = try SpaceParametricSurfaceExpressionParser.parse(
            xFormula: xFormula, yFormula: yFormula, zFormula: zFormula
        )
        let uLower = try SpaceFormulaRealParser.parseFiniteConstant(uLowerFormula)
        let uUpper = try SpaceFormulaRealParser.parseFiniteConstant(uUpperFormula)
        let vLower = try SpaceFormulaRealParser.parseFiniteConstant(vLowerFormula)
        let vUpper = try SpaceFormulaRealParser.parseFiniteConstant(vUpperFormula)
        guard uLower < uUpper, vLower < vUpper else {
            throw SpaceParametricSurfaceDocumentError.invalidDomain
        }
        guard SpaceSamplingCoordinateSequence.make(for: uLower...uUpper, subdivisions: subdivisions) != nil,
              SpaceSamplingCoordinateSequence.make(for: vLower...vUpper, subdivisions: subdivisions) != nil else {
            throw SpaceParametricSurfaceDocumentError.invalidDomain
        }
        self.id = id
        self.xFormula = xFormula
        self.yFormula = yFormula
        self.zFormula = zFormula
        self.uLowerFormula = uLowerFormula
        self.uUpperFormula = uUpperFormula
        self.vLowerFormula = vLowerFormula
        self.vUpperFormula = vUpperFormula
        self.subdivisions = subdivisions
    }

    private enum CodingKeys: String, CodingKey {
        case id, xFormula, yFormula, zFormula, uLowerFormula, uUpperFormula, vLowerFormula, vUpperFormula, subdivisions
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(UUID.self, forKey: .id),
                xFormula: values.decode(Formula.self, forKey: .xFormula),
                yFormula: values.decode(Formula.self, forKey: .yFormula),
                zFormula: values.decode(Formula.self, forKey: .zFormula),
                uLowerFormula: values.decode(Formula.self, forKey: .uLowerFormula),
                uUpperFormula: values.decode(Formula.self, forKey: .uUpperFormula),
                vLowerFormula: values.decode(Formula.self, forKey: .vLowerFormula),
                vUpperFormula: values.decode(Formula.self, forKey: .vUpperFormula),
                subdivisions: values.decode(Int.self, forKey: .subdivisions)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid parametric surface definition"))
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.xFormula.content == rhs.xFormula.content
            && lhs.yFormula.content == rhs.yFormula.content && lhs.zFormula.content == rhs.zFormula.content
            && lhs.uLowerFormula.content == rhs.uLowerFormula.content
            && lhs.uUpperFormula.content == rhs.uUpperFormula.content
            && lhs.vLowerFormula.content == rhs.vLowerFormula.content
            && lhs.vUpperFormula.content == rhs.vUpperFormula.content
            && lhs.subdivisions == rhs.subdivisions
    }
}

public enum SpaceParametricSurfaceDocumentError: Error, Equatable, Sendable {
    case invalidDomain
    case invalidResolution
}

/// A finite triangle candidate sampled in parameter space; invalid cells stay open.
public struct SpaceParametricSurfaceMesh: SpaceTriangleMesh, Sendable {
    /// Stable identity of the authored surface definition.
    public let identity: UUID
    /// Distinguishes this immutable sampled result from later plots of the same definition.
    public let renderRevision = UUID()
    public let vertices: [SpacePoint3D]
    public let triangleIndices: [UInt32]
    public let uRange: ClosedRange<Double>
    public let vRange: ClosedRange<Double>
    public let gridSideLength: Int
    public let omittedParameterSamples: Int
    public let sourceText: String

    public var triangleCount: Int { triangleIndices.count / 3 }

    /// Uniform display scale for large coordinates; mathematical vertices remain unchanged.
    public var displayCoordinateScale: Double {
        let maximumCoordinate = vertices.reduce(0.0) {
            max($0, abs($1.x), abs($1.y), abs($1.z))
        }
        return maximumCoordinate > 100 ? 100 / maximumCoordinate : 1
    }

    fileprivate init(
        identity: UUID = UUID(),
        vertices: [SpacePoint3D],
        triangleIndices: [UInt32],
        uRange: ClosedRange<Double>,
        vRange: ClosedRange<Double>,
        gridSideLength: Int,
        omittedParameterSamples: Int,
        sourceText: String
    ) {
        self.identity = identity
        self.vertices = vertices
        self.triangleIndices = triangleIndices
        self.uRange = uRange
        self.vRange = vRange
        self.gridSideLength = gridSideLength
        self.omittedParameterSamples = omittedParameterSamples
        self.sourceText = sourceText
    }
}

public enum SpaceParametricSurfaceSamplingError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidParameterRange
    case insufficientParameterPrecision
    case invalidResolution
    case cancelled
    case evaluationFailure(RealScalarEvaluation)

    public var description: String {
        switch self {
        case .invalidParameterRange:
            "Enter finite, increasing parameter ranges."
        case .insufficientParameterPrecision:
            "A parameter range is too narrow for the grid resolution."
        case .invalidResolution:
            "Choose a surface grid resolution from 2 to 256 intervals."
        case .cancelled:
            "Parameter-surface sampling was cancelled."
        case .evaluationFailure(let result):
            SpaceSamplingEvaluationFailure(result).description
        }
    }
}

/// Parses variable-free Formula expressions that evaluate to finite real constants.
public enum SpaceFormulaRealParser {
    public static func parseFiniteConstant(_ source: String) throws -> Double {
        try parseFiniteConstant(parseFormula(source))
    }

    public static func parseFormula(_ source: String) throws -> Formula {
        var parser = InfixFormulaParser(source: source)
        return try SpaceFormulaDiagnosticDescription.makeFormula(content: parser.parse())
    }

    public static func parseFiniteConstant(_ formula: Formula) throws -> Double {
        let scope = SymbolScope()
        let expression: Expr
        switch formula.interpret(as: .expression, in: scope) {
        case .expression(let result) where result.isCurrent(for: formula, in: scope):
            expression = result.expression
        case .failure(let diagnostic):
            throw SpaceSurfaceExpressionError.unsupportedFormula(
                SpaceFormulaDiagnosticDescription.message(for: diagnostic.reason)
            )
        case .expression, .condition:
            throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a real parameter endpoint.")
        }
        guard case .value(let value) = RealScalarEvaluator().evaluate(expression, bindings: [:]),
              value.isFinite else {
            throw SpaceSurfaceExpressionError.unsupportedFormula(
                "A parameter endpoint must evaluate to a finite real number."
            )
        }
        return value
    }
}

/// Samples a square parameter domain with a bounded regular grid.
public struct SpaceParametricSurfaceSampler: Sendable {
    private static let cancellationPollingInterval = SpaceSamplingCancellationPolling.interval

    public let evaluator: RealScalarEvaluator

    public init(evaluator: RealScalarEvaluator = RealScalarEvaluator()) {
        self.evaluator = evaluator
    }

    /// Samples independent finite intervals for both parameters and joins only complete cells.
    /// - Parameters:
    ///   - definition: A Formula-interpreted three-component parameterization.
    ///   - uRange: The closed interval sampled for `u`.
    ///   - vRange: The closed interval sampled for `v`.
    ///   - subdivisions: Number of cell intervals per parameter axis, accepted from 2 through 256.
    public func sample(
        _ definition: SpaceParametricSurfaceExpression,
        uRange: ClosedRange<Double>,
        vRange: ClosedRange<Double>,
        subdivisions: Int = 40,
        identity: UUID = UUID(),
        cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceParametricSurfaceMesh {
        guard uRange.lowerBound.isFinite, uRange.upperBound.isFinite,
              uRange.lowerBound < uRange.upperBound,
              vRange.lowerBound.isFinite, vRange.upperBound.isFinite,
              vRange.lowerBound < vRange.upperBound else {
            throw SpaceParametricSurfaceSamplingError.invalidParameterRange
        }
        guard (2...256).contains(subdivisions) else {
            throw SpaceParametricSurfaceSamplingError.invalidResolution
        }
        if cancellation.isCancelled { throw SpaceParametricSurfaceSamplingError.cancelled }

        let side = subdivisions + 1
        guard let uCoordinates = SpaceSamplingCoordinateSequence.make(for: uRange, subdivisions: subdivisions),
              let vCoordinates = SpaceSamplingCoordinateSequence.make(for: vRange, subdivisions: subdivisions) else {
            throw SpaceParametricSurfaceSamplingError.insufficientParameterPrecision
        }
        var vertices: [SpacePoint3D] = []
        vertices.reserveCapacity(side * side)
        var grid = Array(repeating: UInt32.max, count: side * side)
        var omitted = 0
        for row in 0..<side {
            if cancellation.isCancelled { throw SpaceParametricSurfaceSamplingError.cancelled }
            let vValue = vCoordinates[row]
            for column in 0..<side {
                if column > 0,
                   column.isMultiple(of: Self.cancellationPollingInterval),
                   cancellation.isCancelled {
                    throw SpaceParametricSurfaceSamplingError.cancelled
                }
                let uValue = uCoordinates[column]
                let evaluation = definition.evaluate(
                    uValue: uValue,
                    vValue: vValue,
                    using: evaluator
                )
                if case .componentFailure(_, let result) = evaluation,
                   let failure = spaceSamplingFailure(in: [result]) {
                    throw SpaceParametricSurfaceSamplingError.evaluationFailure(failure)
                }
                guard case .point(let point) = evaluation,
                      vertices.count < Int(UInt32.max) else {
                    omitted += 1
                    continue
                }
                grid[row * side + column] = UInt32(vertices.count)
                vertices.append(point)
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(subdivisions * subdivisions * 6)
        for row in 0..<subdivisions {
            if cancellation.isCancelled { throw SpaceParametricSurfaceSamplingError.cancelled }
            for column in 0..<subdivisions {
                let lowerLeft = grid[row * side + column]
                let lowerRight = grid[row * side + column + 1]
                let upperRight = grid[(row + 1) * side + column + 1]
                let upperLeft = grid[(row + 1) * side + column]
                guard lowerLeft != .max, lowerRight != .max,
                      upperRight != .max, upperLeft != .max else { continue }
                indices.append(contentsOf: [lowerLeft, lowerRight, upperRight, lowerLeft, upperRight, upperLeft])
            }
        }

        return SpaceParametricSurfaceMesh(
            identity: identity,
            vertices: vertices,
            triangleIndices: indices,
            uRange: uRange,
            vRange: vRange,
            gridSideLength: side,
            omittedParameterSamples: omitted,
            sourceText: definition.sourceText
        )
    }
}
