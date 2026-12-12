import Foundation
import Metal
import MetalPerformanceShadersGraph

public struct NeuralBinaryNetworkFloat32BatchUpdate: Equatable, Sendable {
    public let inputWeights: [[Float]]
    public let hiddenBiases: [Float]
    public let outputWeights: [Float]
    public let outputBias: Float
    public let meanLoss: Float
    public let deviceRegistryID: UInt64
}

/// Executes one complete mini-batch update for the existing one-hidden-layer network.
/// The command queue is created from the supplied Metal device and all graph tensors are Float32.
public enum NeuralBinaryNetworkMPSGraph {
    public static let implementationVersion = "DataAnalysis.NeuralBinaryNetwork.MPSGraphFloat32.v1"

    public static func updateMiniBatch(
        featureRows: [[Float]], labels: [Float],
        inputWeights: [[Float]], hiddenBiases: [Float], outputWeights: [Float], outputBias: Float,
        learningRate: Float, on device: any MTLDevice
    ) throws -> NeuralBinaryNetworkFloat32BatchUpdate {
        guard let firstRow = featureRows.first, !firstRow.isEmpty,
              labels.count == featureRows.count, labels.allSatisfy({ $0 == 0 || $0 == 1 }),
              inputWeights.count == hiddenBiases.count, !hiddenBiases.isEmpty,
              inputWeights.allSatisfy({ $0.count == firstRow.count }),
              outputWeights.count == hiddenBiases.count,
              featureRows.allSatisfy({ $0.count == firstRow.count && $0.allSatisfy(\.isFinite) }),
              (inputWeights.flatMap { $0 } + hiddenBiases + outputWeights + [outputBias, learningRate]).allSatisfy(\.isFinite),
              learningRate >= 0 else { throw NeuralBinaryNetworkError.invalidConfiguration }

        guard featureRows.count <= Int(Int32.max), firstRow.count <= Int(Int32.max),
              hiddenBiases.count <= Int(Int32.max) else {
            throw NeuralBinaryNetworkError.incompatibleExecutionProfile
        }
        guard let commandQueue = device.makeCommandQueue() else { throw NeuralBinaryNetworkError.gpuDeviceUnavailable }

        let batchCount = featureRows.count
        let featureCount = firstRow.count
        let hiddenCount = hiddenBiases.count
        let graph = MPSGraph()
        graph.options = .synchronizeResults

        let x = graph.placeholder(shape: [batchCount as NSNumber, featureCount as NSNumber], dataType: .float32, name: "features")
        let y = graph.placeholder(shape: [batchCount as NSNumber, 1], dataType: .float32, name: "labels")
        let w1 = graph.placeholder(shape: [featureCount as NSNumber, hiddenCount as NSNumber], dataType: .float32, name: "inputWeights")
        let b1 = graph.placeholder(shape: [1, hiddenCount as NSNumber], dataType: .float32, name: "hiddenBiases")
        let w2 = graph.placeholder(shape: [hiddenCount as NSNumber, 1], dataType: .float32, name: "outputWeights")
        let b2 = graph.placeholder(shape: [1, 1], dataType: .float32, name: "outputBias")

        let hiddenActivation = graph.tanh(
            with: graph.addition(graph.matrixMultiplication(primary: x, secondary: w1, name: "hiddenLinear"), b1, name: "hiddenBias"),
            name: "hiddenTanh"
        )
        let logits = graph.addition(
            graph.matrixMultiplication(primary: hiddenActivation, secondary: w2, name: "outputLinear"),
            b2, name: "outputBias"
        )
        let zero = graph.constant(Data(repeating: 0, count: MemoryLayout<Float>.size), shape: [1], dataType: .float32)
        let one = graph.constant(Data([Float(1)].withUnsafeBytes { Array($0) }), shape: [1], dataType: .float32)
        let stableSoftplus = graph.addition(
            graph.maximum(logits, zero, name: "positiveLogitPart"),
            graph.logarithm(
                with: graph.addition(
                    one,
                    graph.exponent(with: graph.negative(with: graph.absolute(with: logits, name: "absoluteLogits"), name: "negativeAbsoluteLogits"), name: "softplusExponent"),
                    name: "softplusOnePlusExponent"
                ),
                name: "softplusLog"
            ),
            name: "stableSoftplus"
        )
        let perRowLoss = graph.subtraction(
            stableSoftplus,
            graph.multiplication(y, logits, name: "labelTimesLogit"),
            name: "binaryCrossEntropyWithLogits"
        )
        let loss = graph.mean(of: perRowLoss, axes: [0, 1], name: "meanLoss")
        let gradients = graph.gradients(of: loss, with: [w1, b1, w2, b2], name: "batchGradients")
        guard let dw1 = gradients[w1], let db1 = gradients[b1], let dw2 = gradients[w2], let db2 = gradients[b2] else {
            throw NeuralBinaryNetworkError.numericalFailure
        }
        let rate = graph.constant(Data([learningRate].withUnsafeBytes { Array($0) }), shape: [1], dataType: .float32)
        let updatedW1 = graph.subtraction(w1, graph.multiplication(rate, dw1, name: "scaledInputGradient"), name: "updatedInputWeights")
        let updatedB1 = graph.subtraction(b1, graph.multiplication(rate, db1, name: "scaledHiddenBiasGradient"), name: "updatedHiddenBiases")
        let updatedW2 = graph.subtraction(w2, graph.multiplication(rate, dw2, name: "scaledOutputGradient"), name: "updatedOutputWeights")
        let updatedB2 = graph.subtraction(b2, graph.multiplication(rate, db2, name: "scaledOutputBiasGradient"), name: "updatedOutputBias")
        let outputs = [updatedW1, updatedB1, updatedW2, updatedB2, loss]

        let graphDevice = MPSGraphDevice(mtlDevice: device)
        let feeds: [MPSGraphTensor: MPSGraphTensorData] = [
            x: tensorData(flatten(featureRows), shape: [batchCount, featureCount], device: graphDevice),
            y: tensorData(labels, shape: [batchCount, 1], device: graphDevice),
            w1: tensorData(transposed(inputWeights), shape: [featureCount, hiddenCount], device: graphDevice),
            b1: tensorData(hiddenBiases, shape: [1, hiddenCount], device: graphDevice),
            w2: tensorData(outputWeights, shape: [hiddenCount, 1], device: graphDevice),
            b2: tensorData([outputBias], shape: [1, 1], device: graphDevice),
        ]
        let result = graph.run(with: commandQueue, feeds: feeds, targetTensors: outputs, targetOperations: nil)
        guard let updatedW1Data = result[updatedW1], let updatedB1Data = result[updatedB1],
              let updatedW2Data = result[updatedW2], let updatedB2Data = result[updatedB2],
              let lossData = result[loss] else { throw NeuralBinaryNetworkError.numericalFailure }

        let updatedInputWeights = untransposed(readFloats(updatedW1Data, count: featureCount * hiddenCount), rows: hiddenCount, columns: featureCount)
        let updatedHiddenBiases = readFloats(updatedB1Data, count: hiddenCount)
        let updatedOutputWeights = readFloats(updatedW2Data, count: hiddenCount)
        let updatedOutputBias = readFloats(updatedB2Data, count: 1)[0]
        let meanLoss = readFloats(lossData, count: 1)[0]
        guard (updatedInputWeights.flatMap { $0 } + updatedHiddenBiases + updatedOutputWeights + [updatedOutputBias, meanLoss]).allSatisfy(\.isFinite),
              meanLoss >= 0 else { throw NeuralBinaryNetworkError.numericalFailure }

        return NeuralBinaryNetworkFloat32BatchUpdate(
            inputWeights: updatedInputWeights, hiddenBiases: updatedHiddenBiases,
            outputWeights: updatedOutputWeights, outputBias: updatedOutputBias,
            meanLoss: meanLoss, deviceRegistryID: device.registryID
        )
    }

    private static func flatten(_ rows: [[Float]]) -> [Float] { rows.flatMap { $0 } }

    private static func transposed(_ matrix: [[Float]]) -> [Float] {
        guard let first = matrix.first else { return [] }
        return first.indices.flatMap { column in matrix.map { $0[column] } }
    }

    private static func untransposed(_ values: [Float], rows: Int, columns: Int) -> [[Float]] {
        (0 ..< rows).map { row in (0 ..< columns).map { column in values[column * rows + row] } }
    }

    private static func tensorData(_ values: [Float], shape: [Int], device: MPSGraphDevice) -> MPSGraphTensorData {
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return MPSGraphTensorData(device: device, data: data, shape: shape.map(NSNumber.init(value:)), dataType: .float32)
    }

    private static func readFloats(_ value: MPSGraphTensorData, count: Int) -> [Float] {
        let array = value.mpsndarray()
        var values = Array(repeating: Float.zero, count: count)
        values.withUnsafeMutableBufferPointer { buffer in array.readBytes(buffer.baseAddress!, strideBytes: nil) }
        return values
    }
}
