import DataAnalysis
import Foundation

struct TransformerOutputProjectionDraft: Equatable, Sendable {
    var candidateLabelsText = ""
    var weightsText = ""
    var biasText = ""

    init() {}

    init(candidateLabelsText: String, weightsText: String, biasText: String) {
        self.candidateLabelsText = candidateLabelsText
        self.weightsText = weightsText
        self.biasText = biasText
    }

    init(_ configuration: TransformerOutputProjectionConfiguration) {
        candidateLabelsText = configuration.candidateLabels.joined(separator: ", ")
        weightsText = Self.format(configuration.weights)
        biasText = Self.format(configuration.bias)
    }

    func configuration(inputWidth: Int) -> TransformerOutputProjectionConfiguration? {
        let labels = candidateLabelsText
            .components(separatedBy: CharacterSet(charactersIn: ",，\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard labels.allSatisfy({ !$0.isEmpty }),
              let weights = MatrixParameterTextParser.matrix(weightsText),
              let bias = MatrixParameterTextParser.vector(biasText) else { return nil }
        let configuration = TransformerOutputProjectionConfiguration(
            candidateLabels: labels,
            weights: weights,
            bias: bias
        )
        return configuration.isValid(inputWidth: inputWidth) ? configuration : nil
    }

    static func example(inputWidth: Int) -> Self? {
        guard inputWidth > 0 else { return nil }
        let weights = (0 ..< inputWidth).map { index in
            index == 0 ? [1.0, -1.0] : [0.0, 0.0]
        }
        return Self(
            TransformerOutputProjectionConfiguration(
                candidateLabels: ["候选 A", "候选 B"],
                weights: weights,
                bias: [0, 0]
            )
        )
    }

    private static func format(_ matrix: [[Double]]) -> String {
        matrix.map { $0.map { String($0) }.joined(separator: ", ") }.joined(separator: "\n")
    }

    private static func format(_ vector: [Double]) -> String {
        vector.map { String($0) }.joined(separator: ", ")
    }
}
