#if os(macOS)
import SwiftUI
import PlaneRegionLab

@available(macOS 14.0, *)
public struct PlaneCollectionLabEntry: View {
    public init() {}
    public var body: some View { PlaneRegionTestView() }
}
@available(macOS 14.0, *)
public struct PlaneComplexLabEntry: View {
    public init() {}
    public var body: some View { PlaneComplexTestView() }
}
#endif
