import EventKit
import Models

/// EventKit의 첫 알람을 분 단위로 비교한다. 일치할 때는 나머지 알람도 그대로 둔다.
enum CalendarAlarms {
    static func first(_ alarms: [EKAlarm]?, start: Date) -> ScheduleAlert {
        guard let first = alarms?.first else { return .off }
        let offset = first.absoluteDate?.timeIntervalSince(start) ?? first.relativeOffset
        guard let minutes = Int(exactly: (-offset / 60).rounded()) else { return .off }
        return .minutes(minutes)
    }

    /// nil은 기존 배열 유지, 빈 배열은 알람 삭제다.
    static func replacement(for item: ScheduleItem, existing: [EKAlarm]?) -> [EKAlarm]? {
        if item.kind == .event && item.isDateOnly { return nil }
        let alert: ScheduleAlert = item.isDateOnly || (item.kind == .reminder && item.isCompleted) ? .off
            : item.alert ?? ScheduleAlertDefaults()[item.kind]
        guard first(existing, start: item.start) != alert else { return nil }
        guard let offset = alert.relativeOffset else { return [] }
        return [item.kind == .event ? EKAlarm(relativeOffset: offset) : EKAlarm(absoluteDate: item.start.addingTimeInterval(offset))]
    }
}
