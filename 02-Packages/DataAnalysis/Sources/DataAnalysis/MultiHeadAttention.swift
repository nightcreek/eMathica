import Foundation

/// The three input-to-head projections for one attention head.
public struct AttentionHeadWeights: Codable, Equatable, Sendable {
    public let query: [[Double]]
    public let key: [[Double]]
    public let value: [[Double]]

    public init(query: [[Double]], key: [[Double]], value: [[Double]]) {
        self.query = query
        self.key = key
        self.value = value
    }
}

/// The projected matrices and selected-query result for one head.
public struct MultiHeadAttentionHeadResult: Equatable, Sendable {
    public let projection: AttentionProjectionResult
    public let attention: ScaledDotProductAttentionResult

    public init(projection: AttentionProjectionResult, attention: ScaledDotProductAttentionResult) {
        self.projection = projection
        self.attention = attention
    }
}

/// The per-head calculations and the concatenated, output-projected vector.
public struct MultiHeadAttentionResult: Equatable, Sendable {
    public let heads: [MultiHeadAttentionHeadResult]
    public let concatenatedOutput: [Double]
    public let output: [Double]

    public init(heads: [MultiHeadAttentionHeadResult], concatenatedOutput: [Double], output: [Double]) {
        self.heads = heads
        self.concatenatedOutput = concatenatedOutput
        self.output = output
    }
}

/// Outputs for every query position while retaining a detailed trace for one selected query.
public struct MultiHeadAttentionSequenceResult: Equatable, Sendable {
    public let outputs: [[Double]]
    public let selectedQueryRow: Int
    public let selectedQuery: MultiHeadAttentionResult
    /// Whether each query is limited to its own and earlier key rows.
    public let usesCausalVisibility: Bool

    init(
        outputs: [[Double]],
        selectedQueryRow: Int,
        selectedQuery: MultiHeadAttentionResult,
        usesCausalVisibility: Bool
    ) {
        self.outputs = outputs
        self.selectedQueryRow = selectedQueryRow
        self.selectedQuery = selectedQuery
        self.usesCausalVisibility = usesCausalVisibility
    }

    /// Returns the same sequence outputs with a detailed trace for another query row.
    /// Reuses the cached Q/K/V projections and does not reevaluate other query rows.
    /// The work is proportional to the key sequence for each head.
    /// - Parameter queryRow: The zero-based query row to trace.
    /// - Returns: A copy with the requested query trace and unchanged sequence outputs.
    /// - Throws: `MultiHeadAttentionError.invalidQueryIndex` when the row is outside the sequence.
    public func selecting(queryRow: Int) throws -> Self {
        guard outputs.indices.contains(queryRow) else {
            throw MultiHeadAttentionError.invalidQueryIndex
        }
        let projections = selectedQuery.heads.map(\.projection)
        let trace = try MultiHeadAttention.selectedTrace(
            projections: projections,
            output: outputs[queryRow],
            queryRow: queryRow,
            usesCausalVisibility: usesCausalVisibility
        )
        return Self(
            outputs: outputs,
            selectedQueryRow: queryRow,
            selectedQuery: trace,
            usesCausalVisibility: usesCausalVisibility
        )
    }
}

public enum MultiHeadAttentionError: Error, Equatable {
    case tooFewHeads
    case invalidQueryIndex
    case labelCountMismatch(expected: Int, actual: Int)
    case queryKeyWidthMismatch(head: Int, expected: Int, actual: Int)
    case valueWidthMismatch(head: Int, expected: Int, actual: Int)
    case invalidOutputProjection
    case outputProjectionRowCountMismatch(expected: Int, actual: Int)
    case outputProjectionDimensionOverflow
    case headProjectionFailed(head: Int, error: AttentionProjectionError)
    case headAttentionFailed(head: Int, error: ScaledDotProductAttentionError)
    case outputProjectionOverflow(row: Int, column: Int)
}

/// Evaluates multi-head scaled dot-product attention for one selected query row.
///
/// Each head projects the same row-vector input independently. Its selected query
/// attends over the supplied visible keys, and the head outputs are concatenated
/// before applying the output projection. This is an attention sublayer, not a
/// complete Transformer block or a trained model.
public enum MultiHeadAttention {
    public static func evaluate(
        tokenVectors: [[Double]],
        heads headWeights: [AttentionHeadWeights],
        outputWeights: [[Double]],
        tokenLabels: [String],
        selectedQueryRow: Int,
        visibleKeys: [Bool]? = nil
    ) throws -> MultiHeadAttentionResult {
        let projections = try projectHeads(
            tokenVectors: tokenVectors,
            headWeights: headWeights,
            selectedQueryRow: selectedQueryRow,
            tokenLabels: tokenLabels
        )
        return try evaluateQuery(
            projections: projections,
            outputWeights: outputWeights,
            tokenLabels: tokenLabels,
            queryRow: selectedQueryRow,
            visibleKeys: visibleKeys
        )
    }

    /// Evaluates every query row after projecting each head once. Only the selected query retains its detailed trace.
    public static func evaluateSequence(
        tokenVectors: [[Double]],
        heads headWeights: [AttentionHeadWeights],
        outputWeights: [[Double]],
        tokenLabels: [String],
        selectedQueryRow: Int,
        usesCausalVisibility: Bool
    ) throws -> MultiHeadAttentionSequenceResult {
        let projections = try projectHeads(
            tokenVectors: tokenVectors,
            headWeights: headWeights,
            selectedQueryRow: selectedQueryRow,
            tokenLabels: tokenLabels
        )
        var outputs: [[Double]] = []
        outputs.reserveCapacity(tokenVectors.count)
        var selectedResult: MultiHeadAttentionResult?

        for queryRow in tokenVectors.indices {
            try Task.checkCancellation()
            let visibleKeys = usesCausalVisibility
                ? tokenVectors.indices.map { $0 <= queryRow }
                : nil
            let result = try evaluateQuery(
                projections: projections,
                outputWeights: outputWeights,
                tokenLabels: tokenLabels,
                queryRow: queryRow,
                visibleKeys: visibleKeys
            )
            outputs.append(result.output)
            if queryRow == selectedQueryRow { selectedResult = result }
        }

        guard let selectedResult else { throw MultiHeadAttentionError.invalidQueryIndex }
        return MultiHeadAttentionSequenceResult(
            outputs: outputs,
            selectedQueryRow: selectedQueryRow,
            selectedQuery: selectedResult,
            usesCausalVisibility: usesCausalVisibility
        )
    }

    fileprivate static func selectedTrace(
        projections: [AttentionProjectionResult],
        output: [Double],
        queryRow: Int,
        usesCausalVisibility: Bool
    ) throws -> MultiHeadAttentionResult {
        guard let firstProjection = projections.first else {
            throw MultiHeadAttentionError.tooFewHeads
        }
        let tokenCount = firstProjection.keys.count
        let visibleKeys = usesCausalVisibility
            ? (0 ..< tokenCount).map { $0 <= queryRow }
            : nil
        var headResults: [MultiHeadAttentionHeadResult] = []
        headResults.reserveCapacity(projections.count)
        for (headIndex, projection) in projections.enumerated() {
            do {
                let attention = try ScaledDotProductAttention.evaluate(
                    query: projection.queries[queryRow],
                    keys: projection.keys,
                    values: projection.values,
                    visibleKeys: visibleKeys
                )
                headResults.append(MultiHeadAttentionHeadResult(projection: projection, attention: attention))
            } catch let error as ScaledDotProductAttentionError {
                throw MultiHeadAttentionError.headAttentionFailed(head: headIndex, error: error)
            }
        }
        return MultiHeadAttentionResult(
            heads: headResults,
            concatenatedOutput: headResults.flatMap { $0.attention.output },
            output: output
        )
    }

    private static func projectHeads(
        tokenVectors: [[Double]],
        headWeights: [AttentionHeadWeights],
        selectedQueryRow: Int,
        tokenLabels: [String]
    ) throws -> [AttentionProjectionResult] {
        guard headWeights.count >= 2 else { throw MultiHeadAttentionError.tooFewHeads }
        guard let firstInput = tokenVectors.first, !firstInput.isEmpty,
              tokenVectors.indices.contains(selectedQueryRow) else { throw MultiHeadAttentionError.invalidQueryIndex }
        guard tokenLabels.count == tokenVectors.count else {
            throw MultiHeadAttentionError.labelCountMismatch(expected: tokenVectors.count, actual: tokenLabels.count)
        }

        let expectedQueryWidth = headWeights[0].query.first?.count ?? 0
        let expectedValueWidth = headWeights[0].value.first?.count ?? 0
        var projections: [AttentionProjectionResult] = []
        projections.reserveCapacity(headWeights.count)
        for (headIndex, weights) in headWeights.enumerated() {
            do {
                let projection = try AttentionProjection.evaluate(
                    tokenVectors: tokenVectors,
                    queryWeights: weights.query,
                    keyWeights: weights.key,
                    valueWeights: weights.value
                )
                guard projection.queries.first?.count == expectedQueryWidth else {
                    throw MultiHeadAttentionError.queryKeyWidthMismatch(
                        head: headIndex,
                        expected: expectedQueryWidth,
                        actual: projection.queries[0].count
                    )
                }
                guard projection.values.first?.count == expectedValueWidth else {
                    throw MultiHeadAttentionError.valueWidthMismatch(
                        head: headIndex,
                        expected: expectedValueWidth,
                        actual: projection.values[0].count
                    )
                }
                projections.append(projection)
            } catch let error as MultiHeadAttentionError {
                throw error
            } catch let error as AttentionProjectionError {
                throw MultiHeadAttentionError.headProjectionFailed(head: headIndex, error: error)
            }
        }
        return projections
    }

    private static func evaluateQuery(
        projections: [AttentionProjectionResult],
        outputWeights: [[Double]],
        tokenLabels: [String],
        queryRow: Int,
        visibleKeys: [Bool]?
    ) throws -> MultiHeadAttentionResult {
        let expectedValueWidth = projections.first?.values.first?.count ?? 0
        var results: [MultiHeadAttentionHeadResult] = []
        results.reserveCapacity(projections.count)
        for (headIndex, projection) in projections.enumerated() {
            do {
                let attention = try ScaledDotProductAttention.evaluate(
                    query: projection.queries[queryRow], keys: projection.keys, values: projection.values,
                    tokenLabels: tokenLabels, visibleKeys: visibleKeys
                )
                results.append(MultiHeadAttentionHeadResult(projection: projection, attention: attention))
            } catch let error as ScaledDotProductAttentionError {
                throw MultiHeadAttentionError.headAttentionFailed(head: headIndex, error: error)
            }
        }
        let concatenatedOutput = results.flatMap { $0.attention.output }
        guard let firstOutputRow = outputWeights.first, !firstOutputRow.isEmpty,
              outputWeights.allSatisfy({ $0.count == firstOutputRow.count && $0.allSatisfy(\.isFinite) }) else {
            throw MultiHeadAttentionError.invalidOutputProjection
        }
        let expectedRows = projections.count.multipliedReportingOverflow(by: expectedValueWidth)
        guard !expectedRows.overflow else { throw MultiHeadAttentionError.outputProjectionDimensionOverflow }
        guard outputWeights.count == expectedRows.partialValue, outputWeights.count == concatenatedOutput.count else {
            throw MultiHeadAttentionError.outputProjectionRowCountMismatch(expected: concatenatedOutput.count, actual: outputWeights.count)
        }
        let output = try firstOutputRow.indices.map { column -> Double in
            let value = concatenatedOutput.indices.reduce(0.0) { $0 + concatenatedOutput[$1] * outputWeights[$1][column] }
            guard value.isFinite else {
                throw MultiHeadAttentionError.outputProjectionOverflow(row: queryRow, column: column)
            }
            return value
        }
        return MultiHeadAttentionResult(
            heads: zip(projections, results).map {
                MultiHeadAttentionHeadResult(projection: $0.0, attention: $0.1.attention)
            },
            concatenatedOutput: concatenatedOutput,
            output: output
        )
    }
}
