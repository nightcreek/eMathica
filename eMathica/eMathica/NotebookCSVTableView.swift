import Notebook
import SwiftUI

struct NotebookCSVTableView: View {
    let table: NotebookTableContent
    let editing: Bool
    let commitCell: (Int, Int, NotebookTableCell, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let name = table.sourceName {
                Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(table.rows.indices, id: \.self) { row in
                        HStack(alignment: .top, spacing: 1) {
                            ForEach(table.rows[row].indices, id: \.self) { column in
                                let cell = table.rows[row][column]
                                if editing && cell.formula == nil {
                                    Cell(text: cell.text, label: "第 \(row + 1) 行第 \(column + 1) 列") { value in
                                        commitCell(row, column, cell, value)
                                    }
                                } else {
                                    Text(verbatim: cell.text).lineLimit(3)
                                        .frame(width: 112, alignment: .leading)
                                        .padding(5)
                                        .background(.quaternary)
                                }
                            }
                        }
                        .font(row == 0 ? .callout.weight(.semibold) : .callout)
                    }
                }
            }
        }
        .padding(7)
        .accessibilityLabel("Notebook 表格")
    }

    private struct Cell: View {
        let text: String
        let label: String
        let commit: (String) -> Void
        @State private var draft = ""

        var body: some View {
            TextField(label, text: $draft)
                .textFieldStyle(.plain)
                .padding(5)
                .frame(width: 122)
                .background(.quaternary)
                .onChange(of: text, initial: true) { _, value in draft = value }
                .onSubmit { if draft != text { commit(draft) } }
        }
    }
}
