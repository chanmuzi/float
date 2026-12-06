import AppKit
import Models
import SwiftUI

extension ValuePopup {
    package static func alert(label: String, selection: ScheduleAlert?, defaultLabel: String? = nil,
                              theme: Theme, inSettings: Bool = false, choose: @escaping (ScheduleAlert?) -> Void) -> Self {
        let choices = ScheduleAlert.choices(including: selection)
        let offset = inSettings ? CGSize(width: theme.space(.sp3), height: theme.space(.sp1)) : nil
        return Self(label: label, value: selection?.label ?? defaultLabel ?? "", theme: theme, inSettings: inSettings,
                    scheduleField: !inSettings, menuOffset: offset) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.minimumWidth = theme.component(inSettings ? .calendarMenuWidth : .noteMenuWidth)
            func append(_ title: String, tag: Int, selected: Bool) {
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.tag = tag
                item.state = selected ? .on : .off
                item.view = PickerMenuRow(theme: theme, text: title, dot: nil, selected: selected, width: menu.minimumWidth)
                menu.addItem(item)
            }
            if let defaultLabel {
                append(defaultLabel, tag: -1, selected: selection == nil)
                menu.addItem(MenuSeparatorView.item(theme: theme))
            }
            for (index, alert) in choices.enumerated() { append(alert.label, tag: index, selected: selection == alert) }
            return menu
        } choose: { item in
            choose(choices.indices.contains(item.tag) ? choices[item.tag] : nil)
        }
    }
}
