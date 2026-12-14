import Combine
import Foundation
import MathKeyboard
import Observation
import SwiftUI

/// One Notebook canvas owns one relay. Only the mounted, active Space formula editor receives an intent.
@MainActor
@Observable
public final class SpaceEmbeddedMathKeyboardRelay {
    enum Input { case intent(MathKeyboardIntent), cancel }
    struct Delivery {
        let recipient: UUID
        let input: Input
    }

    private var active: UUID?
    @ObservationIgnored private let subject = PassthroughSubject<Delivery, Never>()

    public init() {}
    public var isConnected: Bool { active != nil }

    var deliveries: AnyPublisher<Delivery, Never> { subject.eraseToAnyPublisher() }

    func attach(_ id: UUID) { active = id }

    func detach(_ id: UUID) {
        if active == id { active = nil }
    }

    public func deactivate() { active = nil }

    public func send(_ intent: MathKeyboardIntent) {
        if let active { subject.send(.init(recipient: active, input: .intent(intent))) }
    }

    public func cancel() {
        if let active { subject.send(.init(recipient: active, input: .cancel)) }
    }
}

private enum SpaceExternalMathKeyboardRelayKey: EnvironmentKey {
    static let defaultValue: SpaceEmbeddedMathKeyboardRelay? = nil
}
private enum SpaceExternalMathKeyboardInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    var spaceExternalMathKeyboardRelay: SpaceEmbeddedMathKeyboardRelay? {
        get { self[SpaceExternalMathKeyboardRelayKey.self] }
        set { self[SpaceExternalMathKeyboardRelayKey.self] = newValue }
    }
    /// Moves only the formula strip; projection/canvas size remains unchanged.
    var spaceExternalMathKeyboardInset: CGFloat {
        get { self[SpaceExternalMathKeyboardInsetKey.self] }
        set { self[SpaceExternalMathKeyboardInsetKey.self] = newValue }
    }
}
