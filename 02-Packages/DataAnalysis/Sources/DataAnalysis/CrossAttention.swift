import Foundation

/// Editable author configuration for single-head cross-attention.
/// Query and context rows are independent numerical representations.
public struct CrossAttentionStudy: Codable, Equatable, Sendable {
    public let queryVectors: [[Double]]
    public let contextVectors: [[Double]]
    public let queryWeights: [[Double]]
    public let keyWeights: [[Double]]
    public let valueWeights: [[Double]]
    public let queryLabels: [String]
    public let contextLabels: [String]
    public let selectedQueryRow: Int

    public init(
        queryVectors: [[Double]],
        contextVectors: [[Double]],
        queryWeights: [[Double]],
        keyWeights: [[Double]],
        valueWeights: [[Double]],
        queryLabels: [String],
        contextLabels: [String],
        selectedQueryRow: Int
    ) throws {
        let queryWidth = try Self.validateVectors(queryVectors, kind: .query)
        let contextWidth = try Self.validateVectors(contextVectors, kind: .context)
        let queryKeyWidth = try AttentionProjection.validate(
            queryWeights, kind: .query, inputDimension: queryWidth
        )
        let keyWidth = try AttentionProjection.validate(
            keyWeights, kind: .key, inputDimension: contextWidth
        )
        _ = try AttentionProjection.validate(valueWeights, kind: .value, inputDimension: contextWidth)
        guard queryKeyWidth == keyWidth else {
            throw CrossAttentionError.queryKeyWidthMismatch(query: queryKeyWidth, key: keyWidth)
        }
        guard queryLabels.count == queryVectors.count else {
            throw CrossAttentionError.queryLabelCountMismatch(expected: queryVectors.count, actual: queryLabels.count)
        }
        guard contextLabels.count == contextVectors.count else {
            throw CrossAttentionError.contextLabelCountMismatch(expected: contextVectors.count, actual: contextLabels.count)
        }
        guard queryLabels.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw CrossAttentionError.emptyQueryLabel
        }
        guard contextLabels.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw CrossAttentionError.emptyContextLabel
        }
        guard queryVectors.indices.contains(selectedQueryRow) else {
            throw CrossAttentionError.selectedQueryRowOutOfRange
        }

        self.queryVectors = queryVectors
        self.contextVectors = contextVectors
        self.queryWeights = queryWeights
        self.keyWeights = keyWeights
        self.valueWeights = valueWeights
        self.queryLabels = queryLabels
        self.contextLabels = contextLabels
        self.selectedQueryRow = selectedQueryRow
    }

    /// Creates a small identity-projection example with two queries and three context rows.
    public static func makeTeachingExample() throws -> Self {
        try Self(
            queryVectors: [[1, 0], [0, 1]],
            contextVectors: [[1, 0], [0, 1], [1, 1]],
            queryWeights: [[1, 0], [0, 1]],
            keyWeights: [[1, 0], [0, 1]],
            valueWeights: [[1, 0], [0, 1]],
            queryLabels: ["查询位置 1", "查询位置 2"],
            contextLabels: ["上下文位置 1", "上下文位置 2", "上下文位置 3"],
            selectedQueryRow: 0
        )
    }

    private enum CodingKeys: String, CodingKey {
        case queryVectors, contextVectors, queryWeights, keyWeights, valueWeights
        case queryLabels, contextLabels, selectedQueryRow
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            queryVectors: values.decode([[Double]].self, forKey: .queryVectors),
            contextVectors: values.decode([[Double]].self, forKey: .contextVectors),
            queryWeights: values.decode([[Double]].self, forKey: .queryWeights),
            keyWeights: values.decode([[Double]].self, forKey: .keyWeights),
            valueWeights: values.decode([[Double]].self, forKey: .valueWeights),
            queryLabels: values.decode([String].self, forKey: .queryLabels),
            contextLabels: values.decode([String].self, forKey: .contextLabels),
            selectedQueryRow: values.decode(Int.self, forKey: .selectedQueryRow)
        )
    }

    private static func validateVectors(_ vectors: [[Double]], kind: CrossAttentionInputKind) throws -> Int {
        guard let first = vectors.first else {
            throw kind == .query ? CrossAttentionError.emptyQuerySequence : CrossAttentionError.emptyContextSequence
        }
        guard !first.isEmpty else {
            throw kind == .query
                ? CrossAttentionError.emptyQueryVector(row: 0)
                : CrossAttentionError.emptyContextVector(row: 0)
        }
        let width = first.count
        for (row, vector) in vectors.enumerated() {
            guard !vector.isEmpty else {
                throw kind == .query
                    ? CrossAttentionError.emptyQueryVector(row: row)
                    : CrossAttentionError.emptyContextVector(row: row)
            }
            guard vector.count == width else {
                throw kind == .query
                    ? CrossAttentionError.queryVectorWidthMismatch(row: row, expected: width, actual: vector.count)
                    : CrossAttentionError.contextVectorWidthMismatch(row: row, expected: width, actual: vector.count)
            }
            for (feature, value) in vector.enumerated() where !value.isFinite {
                throw kind == .query
                    ? CrossAttentionError.nonFiniteQuery(row: row, feature: feature)
                    : CrossAttentionError.nonFiniteContext(row: row, feature: feature)
            }
        }
        return width
    }
}

private enum CrossAttentionInputKind {
    case query
    case context
}

/// Failures in cross-attention input, projection, or evaluation.
public enum CrossAttentionError: Error, Equatable, Sendable {
    case emptyQuerySequence
    case emptyContextSequence
    case emptyQueryVector(row: Int)
    case emptyContextVector(row: Int)
    case queryVectorWidthMismatch(row: Int, expected: Int, actual: Int)
    case contextVectorWidthMismatch(row: Int, expected: Int, actual: Int)
    case nonFiniteQuery(row: Int, feature: Int)
    case nonFiniteContext(row: Int, feature: Int)
    case queryKeyWidthMismatch(query: Int, key: Int)
    case queryLabelCountMismatch(expected: Int, actual: Int)
    case contextLabelCountMismatch(expected: Int, actual: Int)
    case emptyQueryLabel
    case emptyContextLabel
    case selectedQueryRowOutOfRange
    case queryProjection(AttentionProjectionError)
    case keyProjection(AttentionProjectionError)
    case valueProjection(AttentionProjectionError)
    case attention(queryRow: Int, error: ScaledDotProductAttentionError)
    case cancelled
}

/// Outputs for all queries and a full attention trace for one selected query.
public struct CrossAttentionResult: Equatable, Sendable {
    public let queryProjections: [[Double]]
    public let keyProjections: [[Double]]
    public let valueProjections: [[Double]]
    public let outputs: [[Double]]
    public let selectedQueryRow: Int
    public let selectedQueryTrace: ScaledDotProductAttentionResult

    init(
        queryProjections: [[Double]],
        keyProjections: [[Double]],
        valueProjections: [[Double]],
        outputs: [[Double]],
        selectedQueryRow: Int,
        selectedQueryTrace: ScaledDotProductAttentionResult
    ) {
        self.queryProjections = queryProjections
        self.keyProjections = keyProjections
        self.valueProjections = valueProjections
        self.outputs = outputs
        self.selectedQueryRow = selectedQueryRow
        self.selectedQueryTrace = selectedQueryTrace
    }
}

/// Computes single-head cross-attention using independent query and context sequences.
public enum CrossAttention {
    /// Projects both sequences, computes every query output, and retains detailed weights only for the selected query.
    ///
    /// - Parameter study: Validated author inputs and projection matrices.
    /// - Returns: All query outputs plus projections and a trace for `study.selectedQueryRow`.
    /// - Throws: `CrossAttentionError` when a projection or attention result is invalid or cancelled.
    public static func evaluate(_ study: CrossAttentionStudy) throws -> CrossAttentionResult {
        do {
            try Task.checkCancellation()
            let queries: [[Double]]
            do {
                queries = try AttentionProjection.project(
                    study.queryVectors, using: study.queryWeights, kind: .query
                )
            } catch let error as AttentionProjectionError {
                throw CrossAttentionError.queryProjection(error)
            }
            let keys: [[Double]]
            do {
                keys = try AttentionProjection.project(
                    study.contextVectors, using: study.keyWeights, kind: .key
                )
            } catch let error as AttentionProjectionError {
                throw CrossAttentionError.keyProjection(error)
            }
            let values: [[Double]]
            do {
                values = try AttentionProjection.project(
                    study.contextVectors, using: study.valueWeights, kind: .value
                )
            } catch let error as AttentionProjectionError {
                throw CrossAttentionError.valueProjection(error)
            }

            var outputs: [[Double]] = []
            outputs.reserveCapacity(queries.count)
            var selectedTrace: ScaledDotProductAttentionResult?
            for row in queries.indices {
                try Task.checkCancellation()
                let result: ScaledDotProductAttentionResult
                do {
                    result = try ScaledDotProductAttention.evaluate(
                        query: queries[row], keys: keys, values: values, tokenLabels: study.contextLabels
                    )
                } catch let error as ScaledDotProductAttentionError {
                    throw CrossAttentionError.attention(queryRow: row, error: error)
                }
                outputs.append(result.output)
                if row == study.selectedQueryRow { selectedTrace = result }
            }

            guard let selectedTrace else { throw CrossAttentionError.selectedQueryRowOutOfRange }
            return CrossAttentionResult(
                queryProjections: queries,
                keyProjections: keys,
                valueProjections: values,
                outputs: outputs,
                selectedQueryRow: study.selectedQueryRow,
                selectedQueryTrace: selectedTrace
            )
        } catch is CancellationError {
            throw CrossAttentionError.cancelled
        }
    }
}
