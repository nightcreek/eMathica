import Foundation
import MathSemantics
import NumericalComputation
import Sampling

/// A Cartesian point in mathematical three-space.
public struct SpacePoint3D: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// A finite sampled display mesh for one explicit scalar surface `z = f(x, y)`.
public struct SpaceSurfaceMesh: Sendable {
    /// Stable identity of the authored surface definition.
    public let identity: UUID
    /// Distinguishes this immutable sampled result from later plots of the same definition.
    public let renderRevision = UUID()
    public let vertices: [SpacePoint3D]
    /// Three consecutive vertex indices form one oriented triangle.
    public let triangleIndices: [UInt32]
    public let sourceText: String
    public let xDomain: ClosedRange<Double>
    public let yDomain: ClosedRange<Double>
    public let gridSideLength: Int
    public let omittedGridPoints: Int

    public var triangleCount: Int { triangleIndices.count / 3 }

    /// A presentation-only z scale that keeps SceneKit coordinates within a practical Float range.
    /// The mathematical sample values remain unchanged in `vertices`.
    public var displayHeightScale: Double {
        let maximumAbsoluteHeight = vertices.reduce(0.0) { max($0, abs($1.z)) }
        return maximumAbsoluteHeight > 100 ? 100 / maximumAbsoluteHeight : 1
    }

    fileprivate init(
        identity: UUID = UUID(),
        vertices: [SpacePoint3D],
        triangleIndices: [UInt32],
        sourceText: String,
        xDomain: ClosedRange<Double>,
        yDomain: ClosedRange<Double>,
        gridSideLength: Int,
        omittedGridPoints: Int
    ) {
        self.identity = identity
        self.vertices = vertices
        self.triangleIndices = triangleIndices
        self.sourceText = sourceText
        self.xDomain = xDomain
        self.yDomain = yDomain
        self.gridSideLength = gridSideLength
        self.omittedGridPoints = omittedGridPoints
    }
}

/// Errors for explicit surface mesh generation.
public enum SpaceSurfaceSamplingError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidDomain
    case insufficientDomainPrecision
    case invalidGridResolution
    case cancelled
    case evaluationFailure(RealScalarEvaluation)

    public var description: String {
        switch self {
        case .invalidDomain:
            "Enter finite, increasing x and y domains."
        case .insufficientDomainPrecision:
            "The selected domain is too narrow for the grid resolution."
        case .invalidGridResolution:
            "Choose a grid resolution from 2 to 256 intervals."
        case .cancelled:
            "Surface sampling was cancelled."
        case .evaluationFailure(let result):
            SpaceSamplingEvaluationFailure(result).description
        }
    }
}

enum SpaceSamplingCoordinateSequence {
    static func make(for range: ClosedRange<Double>, subdivisions: Int) -> [Double]? {
        let span = range.upperBound - range.lowerBound
        let step = span / Double(subdivisions)
        var coordinates: [Double] = []
        coordinates.reserveCapacity(subdivisions + 1)

        for index in 0...subdivisions {
            let coordinate: Double
            if index == 0 {
                coordinate = range.lowerBound
            } else if index == subdivisions {
                coordinate = range.upperBound
            } else if span.isFinite {
                coordinate = range.lowerBound + Double(index) * step
            } else {
                let fraction = Double(index) / Double(subdivisions)
                // Convex interpolation avoids forming the overflowing span across opposite signs.
                coordinate = range.lowerBound * (1 - fraction) + range.upperBound * fraction
            }
            guard coordinate.isFinite,
                  coordinates.last.map({ coordinate > $0 }) ?? true else {
                return nil
            }
            coordinates.append(coordinate)
        }
        return coordinates
    }
}

/// Samples a bounded regular grid for an explicit two-variable scalar expression.
public struct SpaceSurfaceSampler: Sendable {
    public let evaluator: RealScalarEvaluator

    public init(evaluator: RealScalarEvaluator = RealScalarEvaluator()) {
        self.evaluator = evaluator
    }

    /// Evaluates `z = f(x, y)` on a rectangular x/y grid and connects only fully defined cells.
    ///
    /// - Parameters:
    ///   - definition: A Formula-interpreted scalar function of the declared `x` and `y` symbols.
    ///   - xDomain: The finite closed range sampled for x.
    ///   - yDomain: The finite closed range sampled for y.
    ///   - subdivisions: The number of cell intervals per axis; accepted values are 2 through 256.
    /// - Returns: An immutable mesh whose missing cells remain holes.
    public func sample(
        _ definition: SpaceSurfaceExpression,
        xDomain: ClosedRange<Double>,
        yDomain: ClosedRange<Double>,
        subdivisions: Int = 40,
        identity: UUID = UUID(),
        cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceSurfaceMesh {
        guard Self.isValid(xDomain), Self.isValid(yDomain) else {
            throw SpaceSurfaceSamplingError.invalidDomain
        }
        guard (2...256).contains(subdivisions) else {
            throw SpaceSurfaceSamplingError.invalidGridResolution
        }
        if cancellation.isCancelled { throw SpaceSurfaceSamplingError.cancelled }

        let side = subdivisions + 1
        guard let xCoordinates = SpaceSamplingCoordinateSequence.make(for: xDomain, subdivisions: subdivisions),
              let yCoordinates = SpaceSamplingCoordinateSequence.make(for: yDomain, subdivisions: subdivisions) else {
            throw SpaceSurfaceSamplingError.insufficientDomainPrecision
        }
        var vertices: [SpacePoint3D] = []
        vertices.reserveCapacity(side * side)
        var grid = Array(repeating: UInt32.max, count: side * side)
        var omitted = 0
        for row in 0..<side {
            if cancellation.isCancelled { throw SpaceSurfaceSamplingError.cancelled }
            let y = yCoordinates[row]
            for column in 0..<side {
                if SpaceSamplingCancellationPolling.shouldPoll(at: column), cancellation.isCancelled {
                    throw SpaceSurfaceSamplingError.cancelled
                }
                let x = xCoordinates[column]
                let value = evaluator.evaluate(
                    definition.expression,
                    bindings: [definition.x: x, definition.y: y]
                )
                let z: Double
                switch value {
                case .value(let finiteZ) where finiteZ.isFinite:
                    z = finiteZ
                case .undefined:
                    omitted += 1
                    continue
                case .value:
                    throw SpaceSurfaceSamplingError.evaluationFailure(.numericalFailure)
                case .unsupported, .numericalFailure, .budgetExceeded:
                    throw SpaceSurfaceSamplingError.evaluationFailure(value)
                }
                guard vertices.count < Int(UInt32.max) else { continue }
                grid[row * side + column] = UInt32(vertices.count)
                vertices.append(SpacePoint3D(x: x, y: y, z: z))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(subdivisions * subdivisions * 6)
        for row in 0..<subdivisions {
            if cancellation.isCancelled { throw SpaceSurfaceSamplingError.cancelled }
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

        return SpaceSurfaceMesh(
            identity: identity,
            vertices: vertices,
            triangleIndices: indices,
            sourceText: definition.sourceText,
            xDomain: xDomain,
            yDomain: yDomain,
            gridSideLength: side,
            omittedGridPoints: omitted
        )
    }

    /// Convenience for callers that want the same closed range on both axes.
    public func sample(
        _ definition: SpaceSurfaceExpression,
        domain: ClosedRange<Double>,
        subdivisions: Int = 40,
        cancellation: SpaceSamplingCancellation = SpaceSamplingCancellation()
    ) throws -> SpaceSurfaceMesh {
        try sample(
            definition, xDomain: domain, yDomain: domain, subdivisions: subdivisions,
            cancellation: cancellation
        )
    }

    private static func isValid(_ domain: ClosedRange<Double>) -> Bool {
        domain.lowerBound.isFinite
            && domain.upperBound.isFinite
            && domain.lowerBound < domain.upperBound
    }

}

struct SpaceSamplingEvaluationFailure: CustomStringConvertible {
    let result: RealScalarEvaluation

    init(_ result: RealScalarEvaluation) {
        self.result = result
    }

    var description: String {
        switch result {
        case .value, .numericalFailure:
            "A finite numeric result could not be produced for the selected sampling grid."
        case .undefined:
            "The expression is undefined at one or more sampling points."
        case .unsupported:
            "The expression contains an operation that is not supported for sampling."
        case .budgetExceeded:
            "The expression exceeded the evaluation limit for the selected sampling grid."
        }
    }
}

func spaceSamplingFailure(in results: [RealScalarEvaluation]) -> RealScalarEvaluation? {
    for result in results {
        switch result {
        case .value(let value) where value.isFinite:
            continue
        case .undefined:
            continue
        case .value:
            return .numericalFailure
        case .unsupported, .numericalFailure, .budgetExceeded:
            return result
        }
    }
    return nil
}
