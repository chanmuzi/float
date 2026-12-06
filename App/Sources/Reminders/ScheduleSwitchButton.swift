import AppKit
import SwiftUI

/// 공용 스위치 그림 위에서 마우스와 키보드, 접근성 동작을 한 단추가 받는다.
struct ScheduleSwitchButton: NSViewRepresentable {
    let model: ReminderEditorModel
    let focused: (Bool) -> Void

    func makeNSView(context: Context) -> KeyButton {
        let button = KeyButton()
        button.isBordered = false
        button.setButtonType(.switch)
        button.title = ""
        button.setAccessibilityLabel("종일")
        button.isTransparent = true
        button.focusRingType = .none
        button.target = button
        button.action = #selector(KeyButton.toggle)
        return button
    }
    func updateNSView(_ button: KeyButton, context: Context) {
        button.state = model.dateOnly ? .on : .off
        button.model = model
        button.focused = focused
        model.switchField = button
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: KeyButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    final class KeyButton: NSButton {
        weak var model: ReminderEditorModel?
        var focused: ((Bool) -> Void)?
        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { focused?(true) }
            return accepted
        }
        override func resignFirstResponder() -> Bool {
            let accepted = super.resignFirstResponder()
            if accepted { focused?(false) }
            return accepted
        }
        @objc func toggle() { if let model { model.setAllDay(!model.dateOnly) } }
    }
}
