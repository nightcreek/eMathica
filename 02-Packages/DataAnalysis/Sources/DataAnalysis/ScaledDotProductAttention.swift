import Foundation

/// Stable table identities for a copied analysis-sample input.
public struct ProjectedAttentionInputSource: Codable, Equatable, Sendable {
    public let rowIDs: [RowID]
    public let columnIDs: [ColumnID]
    public let columnNames: [String]

    public init(rowIDs: [RowID], columnIDs: [ColumnID], columnNames: [String]) {
        self.rowIDs = rowIDs
        self.columnIDs = columnIDs
        self.columnNames = columnNames
    }
}

public struct ProjectedAttentionInputSnapshot: Equatable, Sendable {
    public let tokenVectors: [[Double]]
    public let source: ProjectedAttentionInputSource
}

/// Editable projection weights for a multi-head attention lesson.
public struct MultiHeadAttentionConfiguration: Codable, Equatable, Sendable {
    public let heads: [AttentionHeadWeights]
    public let outputWeights: [[Double]]
    public let selectedHeadIndex: Int

    public init(heads: [AttentionHeadWeights], outputWeights: [[Double]], selectedHeadIndex: Int = 0) {
        self.heads = heads
        self.outputWeights = outputWeights
        self.selectedHeadIndex = selectedHeadIndex
    }

    func isValid(inputWidth: Int) -> Bool {
        guard heads.count >= 2,
              ProjectedAttentionStudy.isRectangularFinite(outputWeights),
              let firstHead = heads.first,
              firstHead.query.count == inputWidth,
              firstHead.key.count == inputWidth,
              firstHead.value.count == inputWidth,
              let queryWidth = firstHead.query.first?.count,
              let valueWidth = firstHead.value.first?.count else { return false }

        for head in heads {
            guard ProjectedAttentionStudy.isRectangularFinite(head.query),
                  ProjectedAttentionStudy.isRectangularFinite(head.key),
                  ProjectedAttentionStudy.isRectangularFinite(head.value),
                  head.query.count == inputWidth, head.key.count == inputWidth, head.value.count == inputWidth,
                  head.query.first?.count == queryWidth, head.key.first?.count == queryWidth,
                  head.value.first?.count == valueWidth else { return false }
        }

        let expectedOutputRows = heads.count.multipliedReportingOverflow(by: valueWidth)
        guard !expectedOutputRows.overflow else { return false }
        return outputWeights.count == expectedOutputRows.partialValue
            && heads.indices.contains(selectedHeadIndex)
    }
}

public enum ProjectedAttentionInputCaptureError: Error, Equatable, Sendable {
    case emptySample
    case emptySelection
    case duplicateColumnSelection
    case columnNotFound(ColumnID)
    case nonNumericColumn(ColumnID)
    case missingValue(row: RowID, column: ColumnID)
    case invalidValue(row: RowID, column: ColumnID, issue: CellIssue)
}

public struct ProjectedAttentionInputCaptureCellIssue: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case missing
        case invalid(CellIssue)
    }

    public let rowID: RowID
    public let columnID: ColumnID
    public let kind: Kind

    public init(rowID: RowID, columnID: ColumnID, kind: Kind) {
        self.rowID = rowID
        self.columnID = columnID
        self.kind = kind
    }
}

/// Bounded diagnostics for one explicit attempt to capture numeric analysis data as Attention input.
public struct ProjectedAttentionInputCaptureReport: Equatable, Sendable {
    public static let maximumReportedCellIssues = 12

    /// Present only when every selected cell is a valid finite numeric value.
    public let snapshot: ProjectedAttentionInputSnapshot?
    /// A structural error or the first cell error, retained for concise callers.
    public let rejection: ProjectedAttentionInputCaptureError?
    /// First cell issues in analysis row order and source column order.
    public let cellIssues: [ProjectedAttentionInputCaptureCellIssue]
    public let missingCellCount: Int
    public let invalidCellCount: Int

    public var totalCellIssueCount: Int { missingCellCount + invalidCellCount }
    public var omittedCellIssueCount: Int { max(0, totalCellIssueCount - cellIssues.count) }

    init(
        snapshot: ProjectedAttentionInputSnapshot? = nil,
        rejection: ProjectedAttentionInputCaptureError? = nil,
        cellIssues: [ProjectedAttentionInputCaptureCellIssue] = [],
        missingCellCount: Int = 0,
        invalidCellCount: Int = 0
    ) {
        self.snapshot = snapshot
        self.rejection = rejection
        self.cellIssues = cellIssues
        self.missingCellCount = missingCellCount
        self.invalidCellCount = invalidCellCount
    }
}

/// Recomputable author configuration for the projected attention lesson.
public struct ProjectedAttentionStudy: Codable, Equatable, Sendable {
    public let tokenVectors: [[Double]]
    public let queryWeights: [[Double]]
    public let keyWeights: [[Double]]
    public let valueWeights: [[Double]]
    public let tokenLabels: [String]
    /// Zero-based row selected by the author.
    public let selectedQueryRow: Int
    public let usesSinusoidalPositionEncoding: Bool
    public let usesCausalVisibility: Bool
    /// Present when X was copied from an analysis sample; nil means hand-authored input.
    public let inputSource: ProjectedAttentionInputSource?
    /// Optional author-defined multi-head matrices. Missing means the legacy single-head lesson.
    public let multiHeadConfiguration: MultiHeadAttentionConfiguration?
    /// Optional fixed forward-pass parameters for the following encoder-block lesson.
    public let encoderBlockConfiguration: TransformerEncoderBlockConfiguration?
    /// Optional independently configured encoder layers, saved with the same study definition.
    public let encoderStackConfiguration: [TransformerEncoderLayerConfiguration]?

    public init(
        tokenVectors: [[Double]], queryWeights: [[Double]], keyWeights: [[Double]], valueWeights: [[Double]],
        tokenLabels: [String], selectedQueryRow: Int, usesSinusoidalPositionEncoding: Bool,
        usesCausalVisibility: Bool, inputSource: ProjectedAttentionInputSource? = nil,
        multiHeadConfiguration: MultiHeadAttentionConfiguration? = nil,
        encoderBlockConfiguration: TransformerEncoderBlockConfiguration? = nil,
        encoderStackConfiguration: [TransformerEncoderLayerConfiguration]? = nil
    ) throws {
        guard Self.isRectangularFinite(tokenVectors), Self.isRectangularFinite(queryWeights),
              Self.isRectangularFinite(keyWeights), Self.isRectangularFinite(valueWeights),
              let inputWidth = tokenVectors.first?.count,
              queryWeights.count == inputWidth, keyWeights.count == inputWidth,
              queryWeights.first?.count == keyWeights.first?.count,
              valueWeights.count == inputWidth,
              tokenLabels.count == tokenVectors.count, tokenLabels.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              inputSource.map({ source in
                  source.rowIDs.count == tokenVectors.count
                      && source.columnIDs.count == inputWidth
                      && source.columnNames.count == inputWidth
                      && Set(source.rowIDs).count == source.rowIDs.count
                      && Set(source.columnIDs).count == source.columnIDs.count
                      && source.columnNames.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
              }) ?? true,
              multiHeadConfiguration.map({ $0.isValid(inputWidth: inputWidth) }) ?? true,
              encoderBlockConfiguration.map({ $0.isValid(inputWidth: inputWidth) }) ?? true,
              encoderStackConfiguration.map({ !$0.isEmpty && $0.allSatisfy { $0.isValid(inputWidth: inputWidth) } }) ?? true,
              tokenVectors.indices.contains(selectedQueryRow) else {
            throw ScaledDotProductAttentionError.invalidStudyConfiguration
        }
        if encoderBlockConfiguration != nil {
            guard let multiHeadConfiguration,
                  multiHeadConfiguration.outputWeights.first?.count == inputWidth else {
                throw ScaledDotProductAttentionError.invalidStudyConfiguration
            }
        }
        self.tokenVectors = tokenVectors
        self.queryWeights = queryWeights
        self.keyWeights = keyWeights
        self.valueWeights = valueWeights
        self.tokenLabels = tokenLabels
        self.selectedQueryRow = selectedQueryRow
        self.usesSinusoidalPositionEncoding = usesSinusoidalPositionEncoding
        self.usesCausalVisibility = usesCausalVisibility
        self.inputSource = inputSource
        self.multiHeadConfiguration = multiHeadConfiguration
        self.encoderBlockConfiguration = encoderBlockConfiguration
        self.encoderStackConfiguration = encoderStackConfiguration
    }

    /// Copies the selected numeric columns from the current analysis sample into X.
    /// Rows follow the table's analysis-sample order; selected columns follow the table's column order.
    public static func captureInput(
        from table: DataTable,
        columnIDs: [ColumnID]
    ) throws -> ProjectedAttentionInputSnapshot {
        guard !table.rowIDs.isEmpty else { throw ProjectedAttentionInputCaptureError.emptySample }
        guard !columnIDs.isEmpty else { throw ProjectedAttentionInputCaptureError.emptySelection }

        let selectedIDs = Set(columnIDs)
        guard selectedIDs.count == columnIDs.count else {
            throw ProjectedAttentionInputCaptureError.duplicateColumnSelection
        }
        let selectedColumns = table.columns.filter { selectedIDs.contains($0.id) }
        if selectedColumns.count != selectedIDs.count {
            if let missingID = columnIDs.first(where: { table.column(id: $0) == nil }) {
                throw ProjectedAttentionInputCaptureError.columnNotFound(missingID)
            }
            throw ProjectedAttentionInputCaptureError.emptySelection
        }
        for column in selectedColumns {
            guard column.kind == .number else {
                throw ProjectedAttentionInputCaptureError.nonNumericColumn(column.id)
            }
        }

        var vectors = Array(repeating: [Double](), count: table.rowIDs.count)
        for column in selectedColumns {
            for rowIndex in table.rowIDs.indices {
                let rowID = table.rowIDs[rowIndex]
                switch column.cells[rowIndex] {
                case let .number(value):
                    vectors[rowIndex].append(value)
                case .missing:
                    throw ProjectedAttentionInputCaptureError.missingValue(row: rowID, column: column.id)
                case let .invalid(_, issue):
                    throw ProjectedAttentionInputCaptureError.invalidValue(row: rowID, column: column.id, issue: issue)
                case .text, .category, .boolean:
                    throw ProjectedAttentionInputCaptureError.nonNumericColumn(column.id)
                }
            }
        }

        return ProjectedAttentionInputSnapshot(
            tokenVectors: vectors,
            source: ProjectedAttentionInputSource(
                rowIDs: table.rowIDs,
                columnIDs: selectedColumns.map(\.id),
                columnNames: selectedColumns.map(\.name)
            )
        )
    }

    /// Inspects all selected numeric cells and returns a complete snapshot or bounded, ordered diagnostics.
    /// Unlike `captureInput(from:columnIDs:)`, this method reports counts and up to twelve cell locations
    /// so an interactive consumer can show more than the first invalid cell without changing the sample.
    public static func inspectInputCapture(
        from table: DataTable,
        columnIDs: [ColumnID]
    ) -> ProjectedAttentionInputCaptureReport {
        guard !table.rowIDs.isEmpty else {
            return ProjectedAttentionInputCaptureReport(rejection: .emptySample)
        }
        guard !columnIDs.isEmpty else {
            return ProjectedAttentionInputCaptureReport(rejection: .emptySelection)
        }

        let selectedIDs = Set(columnIDs)
        guard selectedIDs.count == columnIDs.count else {
            return ProjectedAttentionInputCaptureReport(rejection: .duplicateColumnSelection)
        }
        let selectedColumns = table.columns.filter { selectedIDs.contains($0.id) }
        guard selectedColumns.count == selectedIDs.count else {
            if let missingID = columnIDs.first(where: { table.column(id: $0) == nil }) {
                return ProjectedAttentionInputCaptureReport(rejection: .columnNotFound(missingID))
            }
            return ProjectedAttentionInputCaptureReport(rejection: .emptySelection)
        }
        if let nonNumericColumn = selectedColumns.first(where: { $0.kind != .number }) {
            return ProjectedAttentionInputCaptureReport(rejection: .nonNumericColumn(nonNumericColumn.id))
        }

        var vectors = Array(repeating: [Double](), count: table.rowIDs.count)
        var cellIssues: [ProjectedAttentionInputCaptureCellIssue] = []
        cellIssues.reserveCapacity(ProjectedAttentionInputCaptureReport.maximumReportedCellIssues)
        var missingCount = 0
        var invalidCount = 0
        var firstCellError: ProjectedAttentionInputCaptureError?

        for rowIndex in table.rowIDs.indices {
            let rowID = table.rowIDs[rowIndex]
            for column in selectedColumns {
                switch column.cells[rowIndex] {
                case let .number(value):
                    vectors[rowIndex].append(value)
                case .missing:
                    missingCount += 1
                    if firstCellError == nil {
                        firstCellError = .missingValue(row: rowID, column: column.id)
                    }
                    if cellIssues.count < ProjectedAttentionInputCaptureReport.maximumReportedCellIssues {
                        cellIssues.append(.init(rowID: rowID, columnID: column.id, kind: .missing))
                    }
                case let .invalid(_, issue):
                    invalidCount += 1
                    if firstCellError == nil {
                        firstCellError = .invalidValue(row: rowID, column: column.id, issue: issue)
                    }
                    if cellIssues.count < ProjectedAttentionInputCaptureReport.maximumReportedCellIssues {
                        cellIssues.append(.init(rowID: rowID, columnID: column.id, kind: .invalid(issue)))
                    }
                case .text, .category, .boolean:
                    return ProjectedAttentionInputCaptureReport(rejection: .nonNumericColumn(column.id))
                }
            }
        }

        guard missingCount == 0, invalidCount == 0 else {
            return ProjectedAttentionInputCaptureReport(
                rejection: firstCellError,
                cellIssues: cellIssues,
                missingCellCount: missingCount,
                invalidCellCount: invalidCount
            )
        }

        return ProjectedAttentionInputCaptureReport(
            snapshot: ProjectedAttentionInputSnapshot(
                tokenVectors: vectors,
                source: ProjectedAttentionInputSource(
                    rowIDs: table.rowIDs,
                    columnIDs: selectedColumns.map(\.id),
                    columnNames: selectedColumns.map(\.name)
                )
            )
        )
    }

    fileprivate static func isRectangularFinite(_ matrix: [[Double]]) -> Bool {
        guard let width = matrix.first?.count, width > 0 else { return false }
        return matrix.allSatisfy { $0.count == width && $0.allSatisfy(\.isFinite) }
    }

    private enum CodingKeys: String, CodingKey {
        case tokenVectors, queryWeights, keyWeights, valueWeights, tokenLabels, selectedQueryRow
        case usesSinusoidalPositionEncoding, usesCausalVisibility, inputSource, multiHeadConfiguration
        case encoderBlockConfiguration, encoderStackConfiguration
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            tokenVectors: try values.decode([[Double]].self, forKey: .tokenVectors),
            queryWeights: try values.decode([[Double]].self, forKey: .queryWeights),
            keyWeights: try values.decode([[Double]].self, forKey: .keyWeights),
            valueWeights: try values.decode([[Double]].self, forKey: .valueWeights),
            tokenLabels: try values.decode([String].self, forKey: .tokenLabels),
            selectedQueryRow: try values.decode(Int.self, forKey: .selectedQueryRow),
            usesSinusoidalPositionEncoding: try values.decode(Bool.self, forKey: .usesSinusoidalPositionEncoding),
            usesCausalVisibility: try values.decode(Bool.self, forKey: .usesCausalVisibility),
            inputSource: try values.decodeIfPresent(ProjectedAttentionInputSource.self, forKey: .inputSource),
            multiHeadConfiguration: try values.decodeIfPresent(MultiHeadAttentionConfiguration.self, forKey: .multiHeadConfiguration),
            encoderBlockConfiguration: try values.decodeIfPresent(TransformerEncoderBlockConfiguration.self, forKey: .encoderBlockConfiguration),
            encoderStackConfiguration: try values.decodeIfPresent([TransformerEncoderLayerConfiguration].self, forKey: .encoderStackConfiguration)
        )
    }
}

public struct ScaledDotProductAttentionResult: Equatable, Sendable {
    /// The unscaled dot product between the query and each key.
    public let rawDotProducts: [Double]?

    /// The divisor applied to each raw dot product to produce `scores`.
    public let scoreDivisor: Double?

    /// Indicates which keys participated in softmax; `true` means visible.
    public let visibleKeys: [Bool]?

    /// The scaled dot-product scores consumed by softmax.
    public let scores: [Double]
    public let weights: [Double]
    public let output: [Double]

    /// Creates a result without raw-dot-product trace values.
    ///
    /// Values returned by `ScaledDotProductAttention.evaluate` include the
    /// trace; this initializer remains available for callers that assemble a
    /// result from already-computed scores, weights, and output.
    public init(scores: [Double], weights: [Double], output: [Double]) {
        rawDotProducts = nil
        scoreDivisor = nil
        visibleKeys = nil
        self.scores = scores
        self.weights = weights
        self.output = output
    }

    /// Creates a result with the intermediate values used by scaled dot-product attention.
    public init(
        rawDotProducts: [Double],
        scoreDivisor: Double,
        visibleKeys: [Bool]? = nil,
        scores: [Double],
        weights: [Double],
        output: [Double]
    ) {
        self.rawDotProducts = rawDotProducts
        self.scoreDivisor = scoreDivisor
        self.visibleKeys = visibleKeys
        self.scores = scores
        self.weights = weights
        self.output = output
    }
}

public enum ScaledDotProductAttentionError: Error, Equatable {
    case emptyQuery
    case emptyTokens
    case keyDimensionMismatch(token: Int, expected: Int, actual: Int)
    case valueRowCountMismatch(expected: Int, actual: Int)
    case emptyValueVector
    case valueDimensionMismatch(token: Int, expected: Int, actual: Int)
    case labelCountMismatch(expected: Int, actual: Int)
    case visibleKeyCountMismatch(expected: Int, actual: Int)
    case noVisibleKeys
    case invalidStudyConfiguration
    case nonFiniteInput
    case nonFiniteScore
    case nonFiniteOutput
}

/// Computes one query's scaled dot-product attention over token keys and values.
/// This is the core attention operation, not a Transformer layer or a trained model.
public enum ScaledDotProductAttention {
    public static func evaluate(
        query: [Double],
        keys: [[Double]],
        values: [[Double]],
        tokenLabels: [String],
        visibleKeys requestedVisibleKeys: [Bool]? = nil
    ) throws -> ScaledDotProductAttentionResult {
        try evaluateCore(
            query: query,
            keys: keys,
            values: values,
            expectedLabelCount: tokenLabels.count,
            visibleKeys: requestedVisibleKeys
        )
    }

    static func evaluate(
        query: [Double],
        keys: [[Double]],
        values: [[Double]],
        visibleKeys: [Bool]?
    ) throws -> ScaledDotProductAttentionResult {
        try evaluateCore(
            query: query,
            keys: keys,
            values: values,
            expectedLabelCount: nil,
            visibleKeys: visibleKeys
        )
    }

    static func evaluateCore(
        query: [Double],
        keys: [[Double]],
        values: [[Double]],
        expectedLabelCount: Int?,
        visibleKeys requestedVisibleKeys: [Bool]?,
        cancellationCheck: () throws -> Void = { try Task.checkCancellation() }
    ) throws -> ScaledDotProductAttentionResult {
        try cancellationCheck()
        var operationsSinceCancellationCheck = 0
        func checkCancellationPeriodically() throws {
            operationsSinceCancellationCheck += 1
            if operationsSinceCancellationCheck == 1_024 {
                try cancellationCheck()
                operationsSinceCancellationCheck = 0
            }
        }

        guard !query.isEmpty else { throw ScaledDotProductAttentionError.emptyQuery }
        guard !keys.isEmpty else { throw ScaledDotProductAttentionError.emptyTokens }
        guard keys.count == values.count else {
            throw ScaledDotProductAttentionError.valueRowCountMismatch(expected: keys.count, actual: values.count)
        }
        if let expectedLabelCount, expectedLabelCount != keys.count {
            throw ScaledDotProductAttentionError.labelCountMismatch(expected: keys.count, actual: expectedLabelCount)
        }
        let visibleKeys = requestedVisibleKeys ?? Array(repeating: true, count: keys.count)
        guard visibleKeys.count == keys.count else {
            throw ScaledDotProductAttentionError.visibleKeyCountMismatch(expected: keys.count, actual: visibleKeys.count)
        }
        var hasVisibleKey = false
        for isVisible in visibleKeys {
            try checkCancellationPeriodically()
            hasVisibleKey = hasVisibleKey || isVisible
        }
        guard hasVisibleKey else { throw ScaledDotProductAttentionError.noVisibleKeys }

        for value in query {
            try checkCancellationPeriodically()
            guard value.isFinite else { throw ScaledDotProductAttentionError.nonFiniteInput }
        }
        for row in keys {
            for value in row {
                try checkCancellationPeriodically()
                guard value.isFinite else { throw ScaledDotProductAttentionError.nonFiniteInput }
            }
        }
        for row in values {
            for value in row {
                try checkCancellationPeriodically()
                guard value.isFinite else { throw ScaledDotProductAttentionError.nonFiniteInput }
            }
        }

        for index in keys.indices {
            try checkCancellationPeriodically()
            guard keys[index].count == query.count else {
                throw ScaledDotProductAttentionError.keyDimensionMismatch(
                    token: index, expected: query.count, actual: keys[index].count
                )
            }
        }
        guard let firstValue = values.first, !firstValue.isEmpty else {
            throw ScaledDotProductAttentionError.emptyValueVector
        }
        for index in values.indices {
            try checkCancellationPeriodically()
            guard values[index].count == firstValue.count else {
                throw ScaledDotProductAttentionError.valueDimensionMismatch(
                    token: index, expected: firstValue.count, actual: values[index].count
                )
            }
        }

        let scoreDivisor = sqrt(Double(query.count))
        var rawDotProducts: [Double] = []
        rawDotProducts.reserveCapacity(keys.count)
        for key in keys {
            var dotProduct = 0.0
            for dimension in query.indices {
                try checkCancellationPeriodically()
                dotProduct += query[dimension] * key[dimension]
            }
            guard dotProduct.isFinite else { throw ScaledDotProductAttentionError.nonFiniteScore }
            rawDotProducts.append(dotProduct)
        }
        var scores: [Double] = []
        scores.reserveCapacity(rawDotProducts.count)
        for rawDotProduct in rawDotProducts {
            try checkCancellationPeriodically()
            let score = rawDotProduct / scoreDivisor
            guard score.isFinite else { throw ScaledDotProductAttentionError.nonFiniteScore }
            scores.append(score)
        }

        var maximum = -Double.infinity
        for index in scores.indices {
            try checkCancellationPeriodically()
            if visibleKeys[index] { maximum = max(maximum, scores[index]) }
        }
        var exponentials: [Double] = []
        exponentials.reserveCapacity(scores.count)
        for index in scores.indices {
            try checkCancellationPeriodically()
            exponentials.append(visibleKeys[index] ? exp(scores[index] - maximum) : 0)
        }
        var total = 0.0
        for exponential in exponentials {
            try checkCancellationPeriodically()
            total += exponential
        }
        var weights: [Double] = []
        weights.reserveCapacity(exponentials.count)
        for exponential in exponentials {
            try checkCancellationPeriodically()
            weights.append(exponential / total)
        }
        var output: [Double] = []
        output.reserveCapacity(firstValue.count)
        for dimension in firstValue.indices {
            var weightedValue = 0.0
            for row in weights.indices {
                try checkCancellationPeriodically()
                weightedValue += weights[row] * values[row][dimension]
            }
            guard weightedValue.isFinite else { throw ScaledDotProductAttentionError.nonFiniteOutput }
            output.append(weightedValue)
        }
        try cancellationCheck()
        return ScaledDotProductAttentionResult(
            rawDotProducts: rawDotProducts,
            scoreDivisor: scoreDivisor,
            visibleKeys: visibleKeys,
            scores: scores,
            weights: weights,
            output: output
        )
    }
}
