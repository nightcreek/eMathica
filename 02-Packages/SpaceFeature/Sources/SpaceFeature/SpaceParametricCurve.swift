import Foundation
import Formula
import MathSemantics
import NumericalComputation
import Sampling

/// A three-component parametric space curve with one shared parameter declaration.
public struct SpaceParametricCurveExpression: Sendable {
    public let xFormula: Formula
    public let yFormula: Formula
    public let zFormula: Formula
    public let xExpression: Expr
    public let yExpression: Expr
    public let zExpression: Expr
    public let parameter: Symbol
    public let sourceText: String

    /// Numerically evaluates all three coordinates at one parameter value without consulting display geometry.
    public func evaluate(parameterValue: Double) -> SpaceParametricCurvePointEvaluation {
        guard parameterValue.isFinite else { return .invalidParameter }
        let bindings = [parameter: parameterValue]
        let evaluator = RealScalarEvaluator()
        let components: [(SpaceParametricCurveCoordinate, RealScalarEvaluation)] = [
            (.x, evaluator.evaluate(xExpression, bindings: bindings)),
            (.y, evaluator.evaluate(yExpression, bindings: bindings)),
            (.z, evaluator.evaluate(zExpression, bindings: bindings))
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
        parameter: Symbol,
        sourceText: String
    ) {
        xFormula = formulas.0
        yFormula = formulas.1
        zFormula = formulas.2
        xExpression = expressions.0
        yExpression = expressions.1
        zExpression = expressions.2
        self.parameter = parameter
        self.sourceText = sourceText
    }
}

/// Identifies one coordinate component of a parametric curve.
public enum SpaceParametricCurveCoordinate: String, Equatable, Sendable {
    /// The first Cartesian coordinate.
    case x
    /// The second Cartesian coordinate.
    case y
    /// The third Cartesian coordinate.
    case z
}

/// Describes the numeric result of evaluating a curve at one parameter value.
public enum SpaceParametricCurvePointEvaluation: Equatable, Sendable {
    /// All coordinate components produced finite numeric values.
    case point(SpacePoint3D)
    /// The supplied parameter was not finite.
    case invalidParameter
    /// One coordinate could not produce a finite numeric value.
    case componentFailure(SpaceParametricCurveCoordinate, RealScalarEvaluation)
}

/// Parses and interprets each coordinate against the same declared parameter `t`.
public enum SpaceParametricCurveExpressionParser {
    public static func parse(x: String, y: String, z: String) throws -> SpaceParametricCurveExpression {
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
            xFormula: formula(x),
            yFormula: formula(y),
            zFormula: formula(z),
            sourceText: "(\(normalized.0), \(normalized.1), \(normalized.2))"
        )
    }

    public static func parse(
        xFormula: Formula, yFormula: Formula, zFormula: Formula, sourceText: String = "(Formula, Formula, Formula)"
    ) throws -> SpaceParametricCurveExpression {
        var scope = SymbolScope()
        let declaration = try scope.addingDeclaration(named: "t")
        scope = declaration.scope
        let parameter = try scope.symbol(for: declaration.declaration)

        func interpret(_ formula: Formula) throws -> Expr {
            switch formula.interpret(as: .expression, in: scope) {
            case .expression(let result) where result.isCurrent(for: formula, in: scope):
                return result.expression
            case .failure(let diagnostic):
                throw SpaceSurfaceExpressionError.unsupportedFormula(
                    SpaceFormulaDiagnosticDescription.message(for: diagnostic.reason)
                )
            case .expression, .condition:
                throw SpaceSurfaceExpressionError.unsupportedFormula("Expected a scalar coordinate expression.")
            }
        }

        let xExpression = try interpret(xFormula)
        let yExpression = try interpret(yFormula)
        let zExpression = try interpret(zFormula)
        return SpaceParametricCurveExpression(
            formulas: (xFormula, yFormula, zFormula),
            expressions: (xExpression, yExpression, zExpression),
            parameter: parameter,
            sourceText: sourceText
        )
    }
}

/// A saved parametric-curve author definition. The sampled polyline is derived and omitted.
public struct SpaceParametricCurveDocument: Equatable, Sendable, Codable {
    public let id: UUID
    public let xFormula: Formula
    public let yFormula: Formula
    public let zFormula: Formula
    public let parameterLowerFormula: Formula
    public let parameterUpperFormula: Formula
    public let subdivisions: Int

    public init(
        id: UUID = UUID(), xFormula: Formula, yFormula: Formula, zFormula: Formula,
        parameterLowerFormula: Formula, parameterUpperFormula: Formula, subdivisions: Int
    ) throws {
        guard (1...4096).contains(subdivisions) else {
            throw SpaceParametricCurveDocumentError.invalidResolution
        }
        _ = try SpaceParametricCurveExpressionParser.parse(xFormula: xFormula, yFormula: yFormula, zFormula: zFormula)
        let lower = try SpaceFormulaRealParser.parseFiniteConstant(parameterLowerFormula)
        let upper = try SpaceFormulaRealParser.parseFiniteConstant(parameterUpperFormula)
        guard lower < upper else {
            throw SpaceParametricCurveDocumentError.invalidDomain
        }
        guard SpaceSamplingCoordinateSequence.make(for: lower...upper, subdivisions: subdivisions) != nil else {
            throw SpaceParametricCurveDocumentError.invalidDomain
        }
        self.id = id
        self.xFormula = xFormula
        self.yFormula = yFormula
        self.zFormula = zFormula
        self.parameterLowerFormula = parameterLowerFormula
        self.parameterUpperFormula = parameterUpperFormula
        self.subdivisions = subdivisions
    }

    private enum CodingKeys: String, CodingKey {
        case id, xFormula, yFormula, zFormula, parameterLowerFormula, parameterUpperFormula, subdivisions
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: values.decode(UUID.self, forKey: .id),
                xFormula: values.decode(Formula.self, forKey: .xFormula),
                yFormula: values.decode(Formula.self, forKey: .yFormula),
                zFormula: values.decode(Formula.self, forKey: .zFormula),
                parameterLowerFormula: values.decode(Formula.self, forKey: .parameterLowerFormula),
                parameterUpperFormula: values.decode(Formula.self, forKey: .parameterUpperFormula),
                subdivisions: values.decode(Int.self, forKey: .subdivisions)
            )
        } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid parametric curve definition"))
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.xFormula.content == rhs.xFormula.content
            && lhs.yFormula.content == rhs.yFormula.content && lhs.zFormula.content == rhs.zFormula.content
            && lhs.parameterLowerFormula.content == rhs.parameterLowerFormula.content
            && lhs.parameterUpperFormula.content == rhs.parameterUpperFormula.content
            && lhs.subdivisions == rhs.subdivisions
    }
}

public enum SpaceParametricCurveDocumentError: Error, Equatable, Sendable {
    case invalidDomain
    case invalidResolution
}

/// Errors for the bounded one-parameter polyline sampler.
public enum SpaceParametricCurveSamplingError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidParameterRange
    case insufficientParameterPrecision
    case invalidResolution
    case cancelled
    case evaluationFailure(RealScalarEvaluation)

    public var description: String {
        switch self {
        case .invalidParameterRange:
            "Enter a finite, increasing parameter range."
        case .insufficientParameterPrecision:
            "The parameter range is too narrow for the sampling resolution."
        case .invalidResolution:
            "Choose a curve sampling resolution from 1 to 4096 intervals."
        case .cancelled:
            "Curve sampling was cancelled."
        case .evaluationFailure(let result):
            SpaceSamplingEvaluationFailure(result).description
        }
    }
}

/// A display polyline candidate. Segment pairs never cross an omitted parameter sample.
public struct SpaceParametricCurveMesh: Sendable {
    /// Stable identity of the authored curve definition.
    public let identity: UUID
    /// Distinguishes this immutable sampled result from later plots of the same definition.
    public let renderRevision = UUID()
    public let vertices: [SpacePoint3D]
    /// Two consecutive indices form a line segment.
    public let segmentIndices: [UInt32]
    public let parameterRange: ClosedRange<Double>
    public let omittedSamples: Int
    public let sourceText: String

    public var segmentCount: Int { segmentIndices.count / 2 }

    /// Uniform display scale for large curve coordinates; source vertices remain unchanged.
    public var displayCoordinateScale: Double {
        let maximumCoordinate = vertices.reduce(0.0) {
            max($0, abs($1.x), abs($1.y), abs($1.z))
        }
        return maximumCoordinate > 100 ? 100 / maximumCoordinate : 1
    }

    fileprivate init(
        identity: UUID = UUID(),
        vertices: [SpacePoint3D],
        segmentIndices: [UInt32],
        parameterRange: ClosedRange<Double>,
        omittedSamples: Int,
        sourceText: String
    ) {
        self.identity = identity
        self.vertices = vertices
        self.segmentIndices = segmentIndices
        self.parameterRange = parameterRange
        self.omittedSamples = omittedSamples
        self.sourceText = sourceText
    }
}

/// Samples all three coordinate expressions at the same parameter values.
public struct SpaceParametricCurveSampler: Sendable {
    public let evaluator: RealScalarEvaluator

    public init(evaluator: RealScalarEvaluator = RealScalarEvaluator()) {
        self.evaluator = evaluator
    }

    /// Samples a finite parameter interval and connects only adjacent defined samples.
    /// - Parameters:
    ///   - definition: The three expressions sharing the declared parameter `t`.
    ///   - parameterRange: A finite closed interval.
    ///   - subdivisions: Number of intervals, accepted from 1 through 4096.
    public func sample(
        _ definition: SpaceParametricCurveExpression,
        parameterRange: ClosedRange<Double>,
        subdivisions: Int = 400,
        identity: UUID = UUID(),
        cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceParametricCurveMesh {
        guard parameterRange.lowerBound.isFinite, parameterRange.upperBound.isFinite,
              parameterRange.lowerBound < parameterRange.upperBound else {
            throw SpaceParametricCurveSamplingError.invalidParameterRange
        }
        guard (1...4096).contains(subdivisions) else {
            throw SpaceParametricCurveSamplingError.invalidResolution
        }
        if cancellation.isCancelled { throw SpaceParametricCurveSamplingError.cancelled }

        guard let parameterValues = SpaceSamplingCoordinateSequence.make(
            for: parameterRange,
            subdivisions: subdivisions
        ) else {
            throw SpaceParametricCurveSamplingError.insufficientParameterPrecision
        }
        var vertices: [SpacePoint3D] = []
        vertices.reserveCapacity(subdivisions + 1)
        var segments: [UInt32] = []
        segments.reserveCapacity(subdivisions * 2)
        var previousIndex: UInt32?
        var omitted = 0

        for parameterValue in parameterValues {
            if cancellation.isCancelled { throw SpaceParametricCurveSamplingError.cancelled }
            let bindings = [definition.parameter: parameterValue]
            let x = evaluator.evaluate(definition.xExpression, bindings: bindings)
            let y = evaluator.evaluate(definition.yExpression, bindings: bindings)
            let z = evaluator.evaluate(definition.zExpression, bindings: bindings)
            let evaluations = [x, y, z]
            if let failure = spaceSamplingFailure(in: evaluations) {
                throw SpaceParametricCurveSamplingError.evaluationFailure(failure)
            }
            guard case .value(let xValue) = x, case .value(let yValue) = y,
                  case .value(let zValue) = z,
                  vertices.count < Int(UInt32.max) else {
                omitted += 1
                previousIndex = nil
                continue
            }

            let currentIndex = UInt32(vertices.count)
            vertices.append(SpacePoint3D(x: xValue, y: yValue, z: zValue))
            if let previousIndex {
                segments.append(previousIndex)
                segments.append(currentIndex)
            }
            previousIndex = currentIndex
        }

        return SpaceParametricCurveMesh(
            identity: identity,
            vertices: vertices,
            segmentIndices: segments,
            parameterRange: parameterRange,
            omittedSamples: omitted,
            sourceText: definition.sourceText
        )
    }
}
