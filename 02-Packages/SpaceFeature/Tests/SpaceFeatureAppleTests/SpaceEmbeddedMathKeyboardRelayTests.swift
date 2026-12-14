import Combine
import Foundation
import Formula
import MathKeyboard
import Testing
@testable import SpaceFeatureApple

@MainActor
@Test func embeddedSpaceKeyboardFocusCannotLeakAcrossEditorsOrNotebooks() throws {
    let relay = SpaceEmbeddedMathKeyboardRelay()
    let anotherNotebook = SpaceEmbeddedMathKeyboardRelay()
    let editorA = try SpaceFormulaEditorModel(formula: Formula(content: []))
    let editorB = try SpaceFormulaEditorModel(formula: Formula(content: []))
    let first = UUID()
    let second = UUID()
    var cancelled: [UUID] = []
    let subscription = relay.deliveries.sink { delivery in
        switch delivery.input {
        case .intent(let intent):
            if delivery.recipient == first { editorA.receiveKeyboardIntent(intent) }
            if delivery.recipient == second { editorB.receiveKeyboardIntent(intent) }
        case .cancel:
            cancelled.append(delivery.recipient)
        }
    }
    defer { subscription.cancel() }

    #expect(!relay.isConnected)
    relay.send(.insertSymbol("x"))
    #expect(editorA.formula.content.isEmpty && editorB.formula.content.isEmpty)
    relay.attach(first)
    relay.send(.insertSymbol("x"))
    #expect(editorA.formula.content == [.symbol("x")])
    #expect(editorB.formula.content.isEmpty)
    relay.attach(second)
    relay.detach(first) // A delayed disappearance must not disconnect the new editor.
    #expect(relay.isConnected)
    anotherNotebook.send(.insertSymbol("z"))
    relay.send(.insertSymbol("y"))
    relay.cancel()
    #expect(cancelled == [second])
    #expect(editorA.formula.content == [.symbol("x")])
    #expect(editorB.formula.content == [.symbol("y")])
    relay.deactivate()
    relay.send(.insertSymbol("z"))
    #expect(!relay.isConnected && editorB.formula.content == [.symbol("y")])
}
