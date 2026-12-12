import Foundation

/// The position vectors and position-adjusted token representations.
public struct SinusoidalPositionEncodingResult: Equatable, Sendable {
    public let encodings: [[Double]]
    public let positionedTokenVectors: [[Double]]

    public init(encodings: [[Double]], positionedTokenVectors: [[Double]]) {
        self.encodings = encodings
        self.positionedTokenVectors = positionedTokenVectors
    }
}

/// Describes invalid token representations or an unrepresentable position addition.
public enum SinusoidalPositionEncodingError: Error, Equatable {
    case emptyTokenSequence
    case emptyTokenVector(row: Int)
    case raggedTokenVectors(row: Int, expected: Int, actual: Int)
    case nonFiniteInput(row: Int, dimension: Int)
}

/// Adds the fixed sinusoidal position signal used by the original Transformer model.
public enum SinusoidalPositionEncoding {
    /// Adds a row-order-based sinusoidal encoding to each token representation.
    ///
    /// The first row has position 0. For model width `d`, even dimensions use
    /// `sin(pos / 10000^(dimension/d))` and odd dimensions use the matching
    /// cosine. An odd model width therefore ends with one sine component.
    ///
    /// - Parameter tokenVectors: A nonempty rectangular matrix of finite token representations.
    /// - Returns: The position vectors and their element-wise sums with the input rows.
    /// - Throws: `SinusoidalPositionEncodingError` for invalid shapes or non-finite input.
    public static func evaluate(tokenVectors: [[Double]]) throws -> SinusoidalPositionEncodingResult {
        try Task.checkCancellation()
        guard let first = tokenVectors.first else {
            throw SinusoidalPositionEncodingError.emptyTokenSequence
        }
        guard !first.isEmpty else {
            throw SinusoidalPositionEncodingError.emptyTokenVector(row: 0)
        }

        let width = first.count
        for (row, vector) in tokenVectors.enumerated() {
            try Task.checkCancellation()
            guard !vector.isEmpty else {
                throw SinusoidalPositionEncodingError.emptyTokenVector(row: row)
            }
            guard vector.count == width else {
                throw SinusoidalPositionEncodingError.raggedTokenVectors(
                    row: row, expected: width, actual: vector.count
                )
            }
            for (dimension, value) in vector.enumerated() {
                if dimension.isMultiple(of: 1024) { try Task.checkCancellation() }
                if !value.isFinite {
                    throw SinusoidalPositionEncodingError.nonFiniteInput(row: row, dimension: dimension)
                }
            }
        }

        var encodings: [[Double]] = []
        encodings.reserveCapacity(tokenVectors.count)
        for position in tokenVectors.indices {
            try Task.checkCancellation()
            var encoding: [Double] = []
            encoding.reserveCapacity(width)
            for dimension in 0 ..< width {
                if dimension.isMultiple(of: 1024) { try Task.checkCancellation() }
                let pairIndex = dimension / 2
                let exponent = Double(2 * pairIndex) / Double(width)
                let angle = Double(position) / Foundation.pow(10_000, exponent)
                encoding.append(dimension.isMultiple(of: 2) ? Foundation.sin(angle) : Foundation.cos(angle))
            }
            encodings.append(encoding)
        }

        var positioned: [[Double]] = []
        positioned.reserveCapacity(tokenVectors.count)
        for row in tokenVectors.indices {
            try Task.checkCancellation()
            var positionedRow: [Double] = []
            positionedRow.reserveCapacity(width)
            for dimension in 0 ..< width {
                if dimension.isMultiple(of: 1024) { try Task.checkCancellation() }
                positionedRow.append(tokenVectors[row][dimension] + encodings[row][dimension])
            }
            positioned.append(positionedRow)
        }
        return SinusoidalPositionEncodingResult(encodings: encodings, positionedTokenVectors: positioned)
    }
}
