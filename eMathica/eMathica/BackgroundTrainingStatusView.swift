import DataAnalysis
import DataFeature
import SwiftUI

struct DataBackgroundTrainingStatusView: View {
    @ObservedObject var store: DataDocumentStore
    let isDataWorkspaceActive: Bool

    var body: some View {
        let state = store.neuralNetworkTrainingState

        if !isDataWorkspaceActive && (state.phase == .running || state.phase == .paused) {
            HStack(spacing: 12) {
                Image(systemName: state.phase == .running ? "cpu" : "pause.circle")
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.phase == .running ? "神经网络训练在后台运行" : "神经网络训练已暂停")
                        .font(.headline)

                    if let progress = state.progress {
                        Text("\(progress.completedEpochs)/\(progress.epochCount) 轮 · \(profileDescription(state.executionProfile))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("app-background-training-progress")
                    } else {
                        Text(profileDescription(state.executionProfile))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if state.phase == .paused {
                        Text("返回 Data 可查看检查点并继续训练。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 12)

                if state.phase == .running {
                    Button("在安全批次边界暂停", action: store.pauseNeuralNetworkTraining)
                        .accessibilityIdentifier("app-background-training-pause")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("app-background-training-status")
        }
    }

    private func profileDescription(_ profile: NeuralBinaryNetworkTrainingProfile?) -> String {
        switch profile {
        case .highPrecisionCPUFloat64: "CPU Float64"
        case .singlePrecisionGPUFloat32: "GPU Float32"
        case nil: "训练模式待确认"
        }
    }
}
