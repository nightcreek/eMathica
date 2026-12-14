@testable import SpaceFeatureApple
import Formula
import MathKeyboard
import Testing

@MainActor
struct SpaceWorkspaceKeyboardRoutingTests {
    private func tuple(_ coordinates: [[FormulaNode]]) throws -> Formula {
        try Formula(content: [.template(FormulaTemplate(kind: .parametric(dimensions: 3),
            branches: coordinates.enumerated().map { .init(.component($0.offset), content: $0.element) }))])
    }

    @Test func curveAndSurfaceTuplesChooseTheirOwnModesWithoutToolbar() throws {
        let session = SpaceWorkspaceSession()
        let curve = try tuple([[.symbol("t")], [.symbol("t")], [.number("0")]])
        #expect(SpaceWorkspaceSession.keyboardTupleMode(curve, current: .explicitSurface) == .parametricCurve)
        #expect(!session.stageKeyboardTuple(curve, for: .parametricSurface))
        #expect(session.mode == .explicitSurface)
        #expect(session.stageKeyboardTuple(curve, for: .parametricCurve))
        #expect(session.mode == .parametricCurve)
        #expect(throws: SpaceEmbeddedCaptureError.self) { try session.captureEmbeddedSnapshot() }
        #expect(session.takeKeyboardTuple(for: .parametricSurface) == nil)
        #expect(session.takeKeyboardTuple(for: .parametricCurve)?.content == curve.content)
        #expect(session.takeKeyboardTuple(for: .parametricCurve) == nil)

        let surface = try tuple([[.symbol("u")], [.symbol("v")],
                                 [.symbol("u"), .typedOperation(.add), .symbol("v")]])
        #expect(SpaceWorkspaceSession.keyboardTupleMode(surface, current: .parametricCurve) == .parametricSurface)
        #expect(session.stageKeyboardTuple(surface, for: .parametricSurface))
        #expect(session.mode == .parametricSurface)
        #expect(session.takeKeyboardTuple(for: .parametricSurface)?.content == surface.content)
    }

    @Test func mixedOrIncompleteTuplesDoNotSwitchModeAndConstantTuplesRespectCurrentView() throws {
        let session = SpaceWorkspaceSession()
        let mixed = try tuple([[.symbol("u")], [.symbol("t")], [.number("0")]])
        let incomplete = try tuple([[.symbol("t")], [.incomplete], [.number("0")]])
        #expect(SpaceWorkspaceSession.keyboardTupleMode(mixed, current: .explicitSurface) == nil)
        #expect(SpaceWorkspaceSession.keyboardTupleMode(incomplete, current: .explicitSurface) == nil)
        #expect(!session.stageKeyboardTuple(mixed, for: .parametricCurve))
        #expect(session.mode == .explicitSurface)
        let constants = try tuple([[.number("1")], [.number("2")], [.number("3")]])
        #expect(SpaceWorkspaceSession.keyboardTupleMode(constants, current: .explicitSurface) == .parametricCurve)
        #expect(SpaceWorkspaceSession.keyboardTupleMode(constants, current: .parametricSurface) == .parametricSurface)
    }
}
