import DataAnalysis
@testable import DataFeature
import Testing

@Test func dataColumnPickerSelectionRepairsStaleIdentityProjection() {
    let currentColumn = DataColumn(
        id: ColumnID(rawValue: "attention-practice-feature-1"),
        name: "输入 1",
        kind: .number,
        cells: [.number(1)]
    )
    let nextColumn = DataColumn(
        id: ColumnID(rawValue: "attention-practice-feature-2"),
        name: "输入 2",
        kind: .number,
        cells: [.number(0)]
    )

    #expect(dataColumnPickerSelection(ColumnID(rawValue: "csv-column-0"), among: [currentColumn, nextColumn]) == currentColumn.id)
    #expect(dataColumnPickerSelection(nextColumn.id, among: [currentColumn, nextColumn]) == nextColumn.id)
    #expect(dataColumnPickerSelection(nil, among: [currentColumn, nextColumn]) == currentColumn.id)
    #expect(dataColumnPickerSelection(currentColumn.id, among: []) == nil)
}
