import AppKit
import SwiftUI

/// Passes ordinary gestures straight to the renderer. Only a double click in this
/// selected object's bounds asks the Notebook host to enter focused editing.
struct NotebookPreviewDoubleClickSurface: NSViewRepresentable {
    let enabled: Bool
    let edit: () -> Void

    func makeNSView(context: Context) -> View {
        View()
    }

    func updateNSView(_ view: View, context: Context) {
        view.action = enabled ? edit : nil
    }

    static func dismantleNSView(_ view: View, coordinator: ()) {
        view.clearMonitor()
    }

    final class View: NSView {
        var action: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            clearMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      event.clickCount == 2,
                      self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)),
                      let action = self.action else { return event }
                action()
                return nil
            }
        }

        func clearMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
