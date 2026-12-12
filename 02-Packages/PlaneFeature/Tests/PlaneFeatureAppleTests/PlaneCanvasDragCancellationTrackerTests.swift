import Testing
@testable import PlaneFeatureApple

@Suite("Plane Canvas drag cancellation tracking")
struct PlaneCanvasDragCancellationTrackerTests {
    @Test func cancellationRemainsRecordedUntilFinishConsumesIt() {
        var tracker = PlaneCanvasDragCancellationTracker()

        tracker.gestureBegan(in: 0)
        tracker.cancel(in: 0)

        let firstFinishWasCancelled = tracker.finish(in: 0)
        let secondFinishWasCancelled = tracker.finish(in: 0)
        #expect(firstFinishWasCancelled)
        #expect(!secondFinishWasCancelled)
    }

    @Test func aNewGestureClearsAnUnconsumedCancellationFromAnInterruptedGesture() {
        var tracker = PlaneCanvasDragCancellationTracker()

        tracker.cancel(in: 1)
        tracker.gestureBegan(in: 1)

        let finishWasCancelled = tracker.finish(in: 1)
        #expect(!finishWasCancelled)
    }

    @Test func cancellationStateIsIndependentAcrossViews() {
        var tracker = PlaneCanvasDragCancellationTracker()

        tracker.cancel(in: 0)
        tracker.gestureBegan(in: 1)

        let firstViewFinishWasCancelled = tracker.finish(in: 0)
        let secondViewFinishWasCancelled = tracker.finish(in: 1)
        #expect(firstViewFinishWasCancelled)
        #expect(!secondViewFinishWasCancelled)
    }
}
