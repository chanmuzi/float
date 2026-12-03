import EventKit
import Models
import Testing
@testable import Scheduling

@Suite struct CalendarAlarmTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func writesRelativeEventsAndAbsoluteRemindersForEachChoice() throws {
        for end in [nil, start.addingTimeInterval(3600)] {
            for alert in ScheduleAlert.presets + [.minutes(120), .minutes(-5)] {
                let item = ScheduleItem(start: start, end: end, alert: alert)
                let previous = EKAlarm(relativeOffset: -42 * 60)
                let alarms = try #require(CalendarAlarms.replacement(for: item, existing: [previous]))
                if let offset = alert.relativeOffset {
                    let first = try #require(alarms.first)
                    #expect(alarms.count == 1)
                    if end == nil { #expect(first.absoluteDate == start.addingTimeInterval(offset)) }
                    else { #expect(first.absoluteDate == nil && first.relativeOffset == offset) }
                } else { #expect(alarms.isEmpty) }
                #expect(CalendarAlarms.first(alarms, start: start) == alert)
            }
        }
    }

    @Test func matchingFirstAlarmPreservesOtherAlarmsAndAllDayEvents() {
        let alarms = [EKAlarm(absoluteDate: start.addingTimeInterval(-7200)), EKAlarm(relativeOffset: 0)]
        var item = ScheduleItem(start: start, alert: .minutes(120))
        #expect(CalendarAlarms.replacement(for: item, existing: alarms) == nil)
        item.isCompleted = true
        #expect(CalendarAlarms.replacement(for: item, existing: alarms)?.isEmpty == true)
        item.isCompleted = false
        item.isDateOnly = true
        #expect(CalendarAlarms.replacement(for: item, existing: alarms)?.isEmpty == true)
        item.end = start.addingTimeInterval(86400)
        item.alert = .off
        #expect(CalendarAlarms.replacement(for: item, existing: alarms) == nil)
        item.isDateOnly = false
        item.alert = .minutes(120)
        #expect(CalendarAlarms.replacement(for: item, existing: alarms) == nil)
    }
}
