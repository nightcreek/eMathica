import SwiftUI

struct MatrixParameterTextEditor: View {
    let title: String
    let explanation: String
    let accessibilityIdentifier: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(title, text: $text, axis: .vertical)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(2 ... 8)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(accessibilityIdentifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
