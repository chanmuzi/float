import Foundation
import Models
import Theme

/// 상단 줄에 무엇을 어떤 색으로 보일지(spec 5.2, 5.5).
/// 키 창에서는 제목과 고정 핀, 경고가 없는 시계가 진해진다(규칙 5).
struct TopRowState: Hashable {
    struct Pin: Hashable {
        var symbolName: String
        var alpha: Double
        var color: ColorToken
        var isOn: Bool
    }

    static let untitled = "제목 없음"

    var paletteID: String?
    var title: String
    /// 제목이 비어 "제목 없음"을 표시하는 중.
    var isTitlePlaceholder: Bool
    var titleColor: ColorToken
    /// 호버로 나타나는 조작의 알파. 고정 핀은 평소에도 보인다.
    var hoverControlsAlpha: Double
    var clockLabel: String?
    var clockColor: ColorToken
    var hasSchedules: Bool { clockLabel != nil }
    var pin: Pin
    var problem: NoteProblem?
    var problemLabel: String?

    init(
        note: Note,
        isPinned: Bool,
        isHovered: Bool,
        isFocused: Bool,
        isEditingTitle: Bool,
        problem: NoteProblem?,
        options: NotePanelDisplayOptions,
        now: Date,
        calendar: Calendar
    ) {
        paletteID = note.colorID?.rawValue
        title = note.title.isEmpty ? Self.untitled : note.title
        isTitlePlaceholder = note.title.isEmpty
        titleColor = isHovered || isFocused || isEditingTitle ? .text : .text3
        hoverControlsAlpha = isHovered ? 1 : 0
        let persistentIconColor: ColorToken = isHovered || isFocused ? .text2 : .text3
        var reminderOptions = options
        reminderOptions.reminder = .time
        let active = note.schedules.filter { !$0.isCompleted && !$0.isDeleted }
        let upcoming = active.filter { $0.isUpcoming(at: now, calendar: calendar) }
        let syncFailed = note.schedules.contains { $0.syncError != nil }
        let first = upcoming.min { ($0.start, $0.id) < ($1.start, $1.id) }
        let warnings = active.map {
            ReminderPresentation.status(item: $0, now: now, options: options, calendar: calendar)
        }.filter(\.isWarning)
        clockColor = warnings.isEmpty ? persistentIconColor : .warn
        if !active.isEmpty {
            var label = "이 노트의 일정 \(active.count)건"
            var describedStatus: ReminderPresentation.Status?
            if let first {
                var display = ReminderPresentation(item: first, now: now, options: reminderOptions, calendar: calendar)
                display.syncFailed = false
                describedStatus = display.status
                label = display.accessibilityLabel + (upcoming.count > 1 ? " +\(upcoming.count - 1)" : "")
            }
            for status in [ReminderPresentation.Status.overdue, .ongoing, .imminent] where status != describedStatus {
                let count = warnings.count { $0 == status }
                if count > 0 { label += " \(status.label) \(count)건" }
            }
            clockLabel = label + (syncFailed ? " 연동 실패, 앱에 저장됨" : "")
        }
        pin = isPinned
            ? Pin(symbolName: "pin.fill", alpha: 1, color: persistentIconColor, isOn: true)
            : Pin(symbolName: "pin", alpha: isHovered ? 1 : 0, color: .text2, isOn: false)
        self.problem = problem
        problemLabel = problem?.accessibilityLabel ?? (active.isEmpty && syncFailed ? "예정 연동 실패" : nil)
    }
}
