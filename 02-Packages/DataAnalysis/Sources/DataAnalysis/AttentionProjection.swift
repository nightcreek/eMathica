import Foundation

/// Identifies one of the three attention projection matrices.
public enum AttentionProjectionKind: String, Equatable, Sendable {
    case query
    case key
    case value
}

/// The projected query, key, and value vectors for every input token.
public struct AttentionProjectionResult: Equatable, Sendable {
    public let queries: [[Double]]
    public let keys: [[Double]]
    public let values: [[Double]]

    public init(queries: [[Double]], keys: [[Double]], values: [[Double]]) {
        self.queries = queries
        self.keys = keys
        self.values = values
    }
}

/// Describes invalid input or an unrepresentable attention projection.
public enum AttentionProjectionError: Error, Equatable, Sendable {
    case emptyTokenSequence
    case emptyTokenVector(token: Int)
    case tokenDimensionMismatch(token: Int, expected: Int, actual: Int)
    case nonFiniteInput
    case emptyWeightMatrix(kind: AttentionProjectionKind)
    case raggedWeightMatrix(kind: AttentionProjectionKind, row: Int, expected: Int, actual: Int)
    case weightInputDimensionMismatch(kind: AttentionProjectionKind, expected: Int, actual: Int)
    case queryKeyDimensionMismatch(query: Int, key: Int)
    case nonFiniteWeight(kind: AttentionProjectionKind)
    case nonFiniteOutput(kind: AttentionProjectionKind, token: Int, dimension: Int)
}

/// Projects token representation vectors into query, key, and value vectors.
public enum AttentionProjection {
    /// Applies row-vector projection matrices to each token representation.
    ///
    /// Each row of `tokenVectors` is one token representation. Each weight
    /// matrix has input-feature rows and output-feature columns, so the result
    /// is `tokenVectors × weights`. Query and key output widths must match;
    /// value output width may differ.
    ///
    /// - Parameters:
    ///   - tokenVectors: A nonempty rectangular matrix of token representations.
    ///   - queryWeights: The query projection matrix, shaped input features by query features.
    ///   - keyWeights: The key projection matrix, shaped input features by key features.
    ///   - valueWeights: The value projection matrix, shaped input features by value features.
    /// - Returns: All projected query, key, and value vectors in input row order.
    /// - Throws: `AttentionProjectionError` when shapes, values, or projected results are invalid.
    public static func evaluate(
        tokenVectors: [[Double]],
        queryWeights: [[Double]],
        keyWeights: [[Double]],
        valueWeights: [[Double]]
    ) throws -> AttentionProjectionResult {
        try Task.checkCancellation()
        guard !tokenVectors.isEmpty else { throw AttentionProjectionError.emptyTokenSequence }
        guard let firstToken = tokenVectors.first, !firstToken.isEmpty else {
            throw AttentionProjectionError.emptyTokenVector(token: 0)
        }

        let inputDimension = firstToken.count
        for (token, vector) in tokenVectors.enumerated() {
            try Task.checkCancellation()
            guard !vector.isEmpty else { throw AttentionProjectionError.emptyTokenVector(token: token) }
            guard vector.count == inputDimension else {
                throw AttentionProjectionError.tokenDimensionMismatch(token: token, expected: inputDimension, actual: vector.count)
            }
            for (dimension, value) in vector.enumerated() {
                if dimension.isMultiple(of: 1024) { try Task.checkCancellation() }
                guard value.isFinite else { throw AttentionProjectionError.nonFiniteInput }
            }
        }

        let queryWidth = try validate(queryWeights, kind: .query, inputDimension: inputDimension)
        let keyWidth = try validate(keyWeights, kind: .key, inputDimension: inputDimension)
        _ = try validate(valueWeights, kind: .value, inputDimension: inputDimension)
        guard queryWidth == keyWidth else {
            throw AttentionProjectionError.queryKeyDimensionMismatch(query: queryWidth, key: keyWidth)
        }

        let queries = try project(tokenVectors, using: queryWeights, kind: .query)
        let keys = try project(tokenVectors, using: keyWeights, kind: .key)
        let values = try project(tokenVectors, using: valueWeights, kind: .value)
        return AttentionProjectionResult(queries: queries, keys: keys, values: values)
    }

    static func validate(
        _ weights: [[Double]],
        kind: AttentionProjectionKind,
        inputDimension: Int
    ) throws -> Int {
        guard !weights.isEmpty, let firstRow = weights.first, !firstRow.isEmpty else {
            throw AttentionProjectionError.emptyWeightMatrix(kind: kind)
        }
        let outputDimension = firstRow.count
        for (row, values) in weights.enumerated() {
            try Task.checkCancellation()
            guard values.count == outputDimension else {
                throw AttentionProjectionError.raggedWeightMatrix(
                    kind: kind, row: row, expected: outputDimension, actual: values.count
                )
            }
            for (column, value) in values.enumerated() {
                if column.isMultiple(of: 1024) { try Task.checkCancellation() }
                guard value.isFinite else { throw AttentionProjectionError.nonFiniteWeight(kind: kind) }
            }
        }
        guard weights.count == inputDimension else {
            throw AttentionProjectionError.weightInputDimensionMismatch(
                kind: kind, expected: inputDimension, actual: weights.count
            )
        }
        return outputDimension
    }

    static func project(
        _ tokenVectors: [[Double]],
        using weights: [[Double]],
        kind: AttentionProjectionKind
    ) throws -> [[Double]] {
        let outputDimension = weights[0].count
        var projectedRows: [[Double]] = []
        projectedRows.reserveCapacity(tokenVectors.count)
        for (token, vector) in tokenVectors.enumerated() {
            try Task.checkCancellation()
            var projectedRow: [Double] = []
            projectedRow.reserveCapacity(outputDimension)
            for output in 0 ..< outputDimension {
                try Task.checkCancellation()
                var value = 0.0
                for input in vector.indices {
                    if input.isMultiple(of: 1024) { try Task.checkCancellation() }
                    value += vector[input] * weights[input][output]
                }
                guard value.isFinite else {
                    throw AttentionProjectionError.nonFiniteOutput(kind: kind, token: token, dimension: output)
                }
                projectedRow.append(value)
            }
            projectedRows.append(projectedRow)
        }
        return projectedRows
    }
}
