import AppKit
import SwiftUI

struct ScheduleTabOrder: NSViewRepresentable {
    let model: ReminderEditorModel
    /// 거꾸로 가는지와 지금 키 입력을 받는 뷰(없으면 nil).
    let step: (Bool, NSView?) -> Void
    func makeNSView(context: Context) -> Monitor { Monitor() }
    func updateNSView(_ view: Monitor, context: Context) { view.model = model; view.step = step }
    static func dismantleNSView(_ view: Monitor, coordinator: ()) { view.stop() }

    final class Monitor: NSView {
        weak var model: ReminderEditorModel?
        var step: ((Bool, NSView?) -> Void)?
        private var token: Any?
        override func viewDidMoveToWindow() {
            stop()
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === window, event.keyCode == 48,
                      event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                      (window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
                if let model, model.datePicker != nil {
                    model.tabFromDate(backward: event.modifierFlags.contains(.shift))
                    return nil
                }
                // 시각을 편집하는 동안에는 AppKit이 세그먼트 사이의 Tab을 처리한다.
                for picker in [model?.startField, model?.endField].compactMap({ $0 }) {
                    if let responder = window?.firstResponder as? NSView,
                       responder === picker || responder.isDescendant(of: picker) || responder === picker.currentEditor() {
                        picker.keyDown(with: event)
                        return nil
                    }
                }
                step?(event.modifierFlags.contains(.shift), window?.firstResponder as? NSView)
                return nil
            }
        }
        func stop() { if let token { NSEvent.removeMonitor(token) }; token = nil }
        isolated deinit { stop() }
    }
}
