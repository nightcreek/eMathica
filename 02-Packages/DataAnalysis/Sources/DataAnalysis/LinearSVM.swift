import Foundation

public enum LinearSVMError: Error, Equatable, Sendable {
    case emptyFeatures
    case featureColumnIDsEmpty
    case duplicateFeatureColumn(ColumnID)
    case featureColumnNotFound(ColumnID)
    case targetColumnNotFound(ColumnID)
    case nonNumericFeatureColumn(ColumnID, kind: ColumnKind)
    case targetColumnNotCategory(ColumnID, kind: ColumnKind)
    case selectedRowNotFound(RowID)
    case missingFeature(row: RowID, column: ColumnID)
    case invalidFeature(row: RowID, column: ColumnID)
    case missingTarget(row: RowID, column: ColumnID)
    case invalidTarget(row: RowID, column: ColumnID)
    case featureNamesNotUnique(String)
    case rowCountMismatch(expected: Int, actual: Int)
    case featureCountMismatch(row: RowID, expected: Int, actual: Int)
    case duplicateRowID(RowID)
    case nonFiniteFeature(row: RowID, feature: String)
    case unknownLabel(row: RowID, label: String)
    case missingClass(String)
    case invalidTestFraction
    case insufficientClassRows(label: String, count: Int)
    case invalidConfiguration
    case invalidPredictionFeatureCount(expected: Int, actual: Int)
    case nonFinitePredictionFeature(index: Int)
    case modelNotConverged(LinearSVMConvergence)
    case unknownEvaluationLabel(row: RowID, label: String)
    case invalidExperimentRecord
    case numericalFailure
}

/// A fixed, finite, two-class training snapshot. Feature scaling is intentionally not implicit.
public struct LinearSVMTrainingData: Equatable, Codable, Sendable {
    public let featureColumnIDs: [ColumnID]
    public let featureNames: [String]
    public let featureRows: [[Double]]
    public let labels: [String]
    public let rowIDs: [RowID]
    public let targetColumnID: ColumnID
    public let negativeLabel: String
    public let positiveLabel: String

    public init(
        table: DataTable,
        selectedRowIDs: [RowID],
        featureColumnIDs: [ColumnID],
        targetColumnID: ColumnID,
        negativeLabel: String,
        positiveLabel: String
    ) throws {
        guard !featureColumnIDs.isEmpty else { throw LinearSVMError.featureColumnIDsEmpty }
        var seenFeatureIDs = Set<ColumnID>()
        for columnID in featureColumnIDs where !seenFeatureIDs.insert(columnID).inserted {
            throw LinearSVMError.duplicateFeatureColumn(columnID)
        }
        guard !selectedRowIDs.isEmpty else { throw LinearSVMError.rowCountMismatch(expected: 1, actual: 0) }
        guard let targetColumn = table.columns.first(where: { $0.id == targetColumnID }) else {
            throw LinearSVMError.targetColumnNotFound(targetColumnID)
        }
        guard targetColumn.kind == .category else {
            throw LinearSVMError.targetColumnNotCategory(targetColumnID, kind: targetColumn.kind)
        }
        let featureColumns = try featureColumnIDs.map { columnID -> DataColumn in
            guard let column = table.columns.first(where: { $0.id == columnID }) else {
                throw LinearSVMError.featureColumnNotFound(columnID)
            }
            guard column.kind == .number else {
                throw LinearSVMError.nonNumericFeatureColumn(columnID, kind: column.kind)
            }
            return column
        }

        var featureRows: [[Double]] = []
        var labels: [String] = []
        for rowID in selectedRowIDs {
            guard let rowIndex = table.rowIDs.firstIndex(of: rowID) else {
                throw LinearSVMError.selectedRowNotFound(rowID)
            }
            var row: [Double] = []
            for column in featureColumns {
                switch column.cells[rowIndex] {
                case let .number(value): row.append(value)
                case .missing: throw LinearSVMError.missingFeature(row: rowID, column: column.id)
                case .invalid: throw LinearSVMError.invalidFeature(row: rowID, column: column.id)
                default: throw LinearSVMError.nonNumericFeatureColumn(column.id, kind: column.kind)
                }
            }
            switch targetColumn.cells[rowIndex] {
            case let .category(label): labels.append(label)
            case .missing: throw LinearSVMError.missingTarget(row: rowID, column: targetColumnID)
            case .invalid: throw LinearSVMError.invalidTarget(row: rowID, column: targetColumnID)
            default: throw LinearSVMError.targetColumnNotCategory(targetColumnID, kind: targetColumn.kind)
            }
            featureRows.append(row)
        }

        try self.init(
            featureColumnIDs: featureColumnIDs,
            featureNames: featureColumns.map(\.name),
            targetColumnID: targetColumnID,
            featureRows: featureRows,
            labels: labels,
            rowIDs: selectedRowIDs,
            negativeLabel: negativeLabel,
            positiveLabel: positiveLabel
        )
    }

    private enum CodingKeys: String, CodingKey {
        case featureColumnIDs, featureNames, featureRows, labels, rowIDs, targetColumnID, negativeLabel, positiveLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                featureColumnIDs: container.decode([ColumnID].self, forKey: .featureColumnIDs),
                featureNames: container.decode([String].self, forKey: .featureNames),
                targetColumnID: container.decode(ColumnID.self, forKey: .targetColumnID),
                featureRows: container.decode([[Double]].self, forKey: .featureRows),
                labels: container.decode([String].self, forKey: .labels),
                rowIDs: container.decode([RowID].self, forKey: .rowIDs),
                negativeLabel: container.decode(String.self, forKey: .negativeLabel),
                positiveLabel: container.decode(String.self, forKey: .positiveLabel)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .featureRows, in: container, debugDescription: "Invalid SVM training snapshot.")
        }
    }

    private init(
        featureColumnIDs: [ColumnID],
        featureNames: [String],
        targetColumnID: ColumnID,
        featureRows: [[Double]],
        labels: [String],
        rowIDs: [RowID],
        negativeLabel: String,
        positiveLabel: String
    ) throws {
        guard !featureColumnIDs.isEmpty else { throw LinearSVMError.featureColumnIDsEmpty }
        guard featureNames.count == featureColumnIDs.count else { throw LinearSVMError.invalidConfiguration }
        var seenFeatureIDs = Set<ColumnID>()
        for columnID in featureColumnIDs where !seenFeatureIDs.insert(columnID).inserted {
            throw LinearSVMError.duplicateFeatureColumn(columnID)
        }
        var seenNames = Set<String>()
        for name in featureNames {
            let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty, seenNames.insert(normalized).inserted else {
                throw LinearSVMError.featureNamesNotUnique(name)
            }
        }
        guard !featureRows.isEmpty else { throw LinearSVMError.rowCountMismatch(expected: 1, actual: 0) }
        guard featureRows.count == labels.count else {
            throw LinearSVMError.rowCountMismatch(expected: featureRows.count, actual: labels.count)
        }
        guard featureRows.count == rowIDs.count else {
            throw LinearSVMError.rowCountMismatch(expected: featureRows.count, actual: rowIDs.count)
        }
        guard !negativeLabel.isEmpty, !positiveLabel.isEmpty, negativeLabel != positiveLabel else {
            throw LinearSVMError.invalidConfiguration
        }

        var seenRowIDs = Set<RowID>()
        for (index, rowID) in rowIDs.enumerated() {
            guard seenRowIDs.insert(rowID).inserted else { throw LinearSVMError.duplicateRowID(rowID) }
            let values = featureRows[index]
            guard values.count == featureNames.count else {
                throw LinearSVMError.featureCountMismatch(row: rowID, expected: featureNames.count, actual: values.count)
            }
            for (featureIndex, value) in values.enumerated() where !value.isFinite {
                throw LinearSVMError.nonFiniteFeature(row: rowID, feature: featureNames[featureIndex])
            }
            let label = labels[index]
            guard label == negativeLabel || label == positiveLabel else {
                throw LinearSVMError.unknownLabel(row: rowID, label: label)
            }
        }
        guard labels.contains(negativeLabel) else { throw LinearSVMError.missingClass(negativeLabel) }
        guard labels.contains(positiveLabel) else { throw LinearSVMError.missingClass(positiveLabel) }

        self.featureColumnIDs = featureColumnIDs
        self.featureNames = featureNames
        self.featureRows = featureRows
        self.labels = labels
        self.rowIDs = rowIDs
        self.targetColumnID = targetColumnID
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
    }
}

/// C is the coefficient on the sum of squared hinge losses in the documented objective.
public struct LinearSVMConfiguration: Equatable, Codable, Sendable {
    public let c: Double
    public let maximumIterations: Int
    public let gradientTolerance: Double

    public init(c: Double, maximumIterations: Int = 20_000, gradientTolerance: Double = 1e-6) throws {
        guard c.isFinite, c > 0,
              maximumIterations > 0,
              gradientTolerance.isFinite, gradientTolerance > 0 else {
            throw LinearSVMError.invalidConfiguration
        }
        self.c = c
        self.maximumIterations = maximumIterations
        self.gradientTolerance = gradientTolerance
    }

    private enum CodingKeys: String, CodingKey { case c, maximumIterations, gradientTolerance }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                c: container.decode(Double.self, forKey: .c),
                maximumIterations: container.decode(Int.self, forKey: .maximumIterations),
                gradientTolerance: container.decode(Double.self, forKey: .gradientTolerance)
            )
        } catch {
            throw DecodingError.dataCorruptedError(forKey: .c, in: container, debugDescription: "Invalid linear SVM configuration.")
        }
    }
}

public enum LinearSVMConvergence: String, Equatable, Codable, Sendable {
    case converged
    case iterationLimit
    case lineSearchFailed
}

/// A sparse snapshot of the deterministic optimizer's actual training state.
public struct LinearSVMTrainingProgress: Equatable, Sendable {
    public let acceptedIterations: Int
    public let maximumIterations: Int
    public let objectiveValue: Double
    public let gradientNorm: Double
}

public struct LinearSVMPrediction: Equatable, Sendable {
    public let decisionValue: Double
    public let label: String
}

public struct LinearSVMModel: Equatable, Codable, Sendable {
    public let featureColumnIDs: [ColumnID]
    public let featureNames: [String]
    public let weights: [Double]
    public let intercept: Double
    public let negativeLabel: String
    public let positiveLabel: String
    public let configuration: LinearSVMConfiguration
    public let trainingRowIDs: [RowID]
    public let targetColumnID: ColumnID
    public let objectiveValue: Double
    public let gradientNorm: Double
    public let iterations: Int
    public let convergence: LinearSVMConvergence

    public static let methodVersion = "DataAnalysis.LinearSVM.SquaredHinge.v1"

    fileprivate init(
        data: LinearSVMTrainingData,
        configuration: LinearSVMConfiguration,
        weights: [Double],
        intercept: Double,
        objectiveValue: Double,
        gradientNorm: Double,
        iterations: Int,
        convergence: LinearSVMConvergence
    ) {
        featureColumnIDs = data.featureColumnIDs
        featureNames = data.featureNames
        self.weights = weights
        self.intercept = intercept
        negativeLabel = data.negativeLabel
        positiveLabel = data.positiveLabel
        self.configuration = configuration
        trainingRowIDs = data.rowIDs
        targetColumnID = data.targetColumnID
        self.objectiveValue = objectiveValue
        self.gradientNorm = gradientNorm
        self.iterations = iterations
        self.convergence = convergence
    }

    private enum CodingKeys: String, CodingKey {
        case featureColumnIDs, featureNames, weights, intercept, negativeLabel, positiveLabel
        case configuration, trainingRowIDs, targetColumnID, objectiveValue, gradientNorm, iterations, convergence
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let featureColumnIDs = try container.decode([ColumnID].self, forKey: .featureColumnIDs)
        let featureNames = try container.decode([String].self, forKey: .featureNames)
        let normalizedFeatureNames = featureNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let weights = try container.decode([Double].self, forKey: .weights)
        let intercept = try container.decode(Double.self, forKey: .intercept)
        let negativeLabel = try container.decode(String.self, forKey: .negativeLabel)
        let positiveLabel = try container.decode(String.self, forKey: .positiveLabel)
        let trainingRowIDs = try container.decode([RowID].self, forKey: .trainingRowIDs)
        let targetColumnID = try container.decode(ColumnID.self, forKey: .targetColumnID)
        let objectiveValue = try container.decode(Double.self, forKey: .objectiveValue)
        let gradientNorm = try container.decode(Double.self, forKey: .gradientNorm)
        let iterations = try container.decode(Int.self, forKey: .iterations)

        guard !featureColumnIDs.isEmpty,
              featureColumnIDs.count == featureNames.count,
              featureNames.count == weights.count,
              Set(featureColumnIDs).count == featureColumnIDs.count,
              normalizedFeatureNames.allSatisfy({ !$0.isEmpty }),
              Set(normalizedFeatureNames).count == normalizedFeatureNames.count,
              weights.allSatisfy(\.isFinite), intercept.isFinite,
              !featureColumnIDs.contains(targetColumnID),
              !negativeLabel.isEmpty, !positiveLabel.isEmpty, negativeLabel != positiveLabel,
              !trainingRowIDs.isEmpty, Set(trainingRowIDs).count == trainingRowIDs.count,
              objectiveValue.isFinite, objectiveValue >= 0,
              gradientNorm.isFinite, gradientNorm >= 0, iterations >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .weights, in: container, debugDescription: "Invalid linear SVM model artifact.")
        }

        self.featureColumnIDs = featureColumnIDs
        self.featureNames = featureNames
        self.weights = weights
        self.intercept = intercept
        self.negativeLabel = negativeLabel
        self.positiveLabel = positiveLabel
        configuration = try container.decode(LinearSVMConfiguration.self, forKey: .configuration)
        self.trainingRowIDs = trainingRowIDs
        self.targetColumnID = targetColumnID
        self.objectiveValue = objectiveValue
        self.gradientNorm = gradientNorm
        self.iterations = iterations
        convergence = try container.decode(LinearSVMConvergence.self, forKey: .convergence)
    }

    public func predict(features: [Double]) throws -> LinearSVMPrediction {
        guard convergence == .converged else {
            throw LinearSVMError.modelNotConverged(convergence)
        }
        guard features.count == weights.count else {
            throw LinearSVMError.invalidPredictionFeatureCount(expected: weights.count, actual: features.count)
        }
        for (index, value) in features.enumerated() where !value.isFinite {
            throw LinearSVMError.nonFinitePredictionFeature(index: index)
        }
        let score = zip(weights, features).reduce(intercept) { $0 + $1.0 * $1.1 }
        guard score.isFinite else { throw LinearSVMError.numericalFailure }
        return LinearSVMPrediction(decisionValue: score, label: score >= 0 ? positiveLabel : negativeLabel)
    }
}

/// Deterministic batch-gradient solver for a linear binary SVM with squared hinge loss.
public enum LinearSVMTrainer {
    public static func fit(
        _ data: LinearSVMTrainingData,
        configuration: LinearSVMConfiguration,
        onProgress: @escaping @Sendable (LinearSVMTrainingProgress) async -> Void = { _ in }
    ) async throws -> LinearSVMModel {
        try Task.checkCancellation()
        var weights = Array(repeating: 0.0, count: data.featureNames.count)
        var intercept = 0.0
        var acceptedSteps = 0
        var stepSize = 1.0
        var convergence: LinearSVMConvergence = .iterationLimit
        var state = try await objectiveAndGradient(
            data: data, configuration: configuration, weights: weights, intercept: intercept
        )
        let initialNormSquared = state.gradient.reduce(0.0) { $0 + $1 * $1 }
        guard initialNormSquared.isFinite else { throw LinearSVMError.numericalFailure }
        await onProgress(LinearSVMTrainingProgress(
            acceptedIterations: 0,
            maximumIterations: configuration.maximumIterations,
            objectiveValue: state.value,
            gradientNorm: initialNormSquared.squareRoot()
        ))

        for _ in 0 ..< configuration.maximumIterations {
            try Task.checkCancellation()
            let normSquared = state.gradient.reduce(0.0) { $0 + $1 * $1 }
            guard normSquared.isFinite else { throw LinearSVMError.numericalFailure }
            let gradientNorm = normSquared.squareRoot()
            if gradientNorm <= configuration.gradientTolerance {
                convergence = .converged
                break
            }

            var candidateStep = stepSize
            var accepted: (weights: [Double], intercept: Double, state: ObjectiveState)?
            for _ in 0 ..< 64 {
                let candidateWeights = zip(weights, state.gradient).map { $0 - candidateStep * $1 }
                let candidateIntercept = intercept - candidateStep * state.gradient[data.featureNames.count]
                do {
                    let candidateState = try await objectiveAndGradient(
                        data: data,
                        configuration: configuration,
                        weights: candidateWeights,
                        intercept: candidateIntercept
                    )
                    if candidateState.value <= state.value - 1e-4 * candidateStep * normSquared {
                        accepted = (candidateWeights, candidateIntercept, candidateState)
                        break
                    }
                } catch LinearSVMError.numericalFailure {
                    // A non-finite trial point can still be recoverable with a shorter step.
                }
                candidateStep *= 0.5
            }
            guard let accepted else {
                convergence = .lineSearchFailed
                break
            }
            weights = accepted.weights
            intercept = accepted.intercept
            state = accepted.state
            acceptedSteps += 1
            stepSize = min(candidateStep * 1.5, 1e6)
            if acceptedSteps.isMultiple(of: 128) {
                let progressNormSquared = state.gradient.reduce(0.0) { $0 + $1 * $1 }
                guard progressNormSquared.isFinite else { throw LinearSVMError.numericalFailure }
                await onProgress(LinearSVMTrainingProgress(
                    acceptedIterations: acceptedSteps,
                    maximumIterations: configuration.maximumIterations,
                    objectiveValue: state.value,
                    gradientNorm: progressNormSquared.squareRoot()
                ))
            }
        }

        let finalNormSquared = state.gradient.reduce(0.0) { $0 + $1 * $1 }
        guard finalNormSquared.isFinite else { throw LinearSVMError.numericalFailure }
        let finalGradientNorm = finalNormSquared.squareRoot()
        if finalGradientNorm <= configuration.gradientTolerance { convergence = .converged }
        if !acceptedSteps.isMultiple(of: 128) {
            await onProgress(LinearSVMTrainingProgress(
                acceptedIterations: acceptedSteps,
                maximumIterations: configuration.maximumIterations,
                objectiveValue: state.value,
                gradientNorm: finalGradientNorm
            ))
        }
        return LinearSVMModel(
            data: data,
            configuration: configuration,
            weights: weights,
            intercept: intercept,
            objectiveValue: state.value,
            gradientNorm: finalGradientNorm,
            iterations: acceptedSteps,
            convergence: convergence
        )
    }

    private struct ObjectiveState {
        let value: Double
        let gradient: [Double]
    }

    private static func objectiveAndGradient(
        data: LinearSVMTrainingData,
        configuration: LinearSVMConfiguration,
        weights: [Double],
        intercept: Double
    ) async throws -> ObjectiveState {
        var objective = weights.reduce(0.0) { $0 + 0.5 * $1 * $1 }
        var gradient = weights
        gradient.append(0)

        for index in data.featureRows.indices {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            let features = data.featureRows[index]
            let score = zip(weights, features).reduce(intercept) { $0 + $1.0 * $1.1 }
            let sign = data.labels[index] == data.positiveLabel ? 1.0 : -1.0
            let hinge = 1 - sign * score
            guard score.isFinite, hinge.isFinite else { throw LinearSVMError.numericalFailure }
            if hinge > 0 {
                objective += configuration.c * hinge * hinge
                let factor = -2 * configuration.c * sign * hinge
                for featureIndex in features.indices {
                    gradient[featureIndex] += factor * features[featureIndex]
                }
                gradient[weights.count] += factor
            }
        }
        guard objective.isFinite, gradient.allSatisfy(\.isFinite) else {
            throw LinearSVMError.numericalFailure
        }
        return ObjectiveState(value: objective, gradient: gradient)
    }
}
