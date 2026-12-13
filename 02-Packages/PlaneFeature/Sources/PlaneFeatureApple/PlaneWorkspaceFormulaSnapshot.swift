#if canImport(SwiftUI) && canImport(AppKit) && canImport(CoreText) && canImport(CoreGraphics)
import Formula

extension PlaneWorkspaceModel {
    /// Copies the selected explicit row's last confirmed notation, not its draft.
    /// The copy has a fresh editing basis. This does not commit, discard, or sample
    /// anything. Parametric and polar rows are not exported as single formulas.
    public func copySelectedCommittedFormula() throws -> Formula? {
        let plot = selectedPlot
        guard plot.curveAuthoringMode == .explicit,
              let confirmed = plot.committedNotation(for: .explicitFunction),
              !confirmed.content.isEmpty else { return nil }
        return try Formula(content: confirmed.content)
    }
}
#endif
