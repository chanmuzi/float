import Models
import SwiftUI

extension ReminderPresentation {
    package static func nextRefresh(items: [ScheduleItem], now: Date, options: NoteDisplayOptions, calendar: Calendar) -> Date? {
        items.compactMap { nextRefresh(item: $0, now: now, options: options, calendar: calendar) }.min()
    }
}

extension View {
    /// 목록이 바뀌거나 닫히면 SwiftUI가 이전 시각을 기다리던 작업을 취소한다.
    package func onScheduleRefresh(at date: Date?, perform: @escaping @MainActor () -> Void) -> some View {
        modifier(ScheduleRefreshModifier(date: date, perform: perform))
    }
}

private struct ScheduleRefreshModifier: ViewModifier {
    let date: Date?
    let perform: @MainActor () -> Void

    func body(content: Content) -> some View {
        content.task(id: date) {
            guard let date else { return }
            try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            perform()
        }
    }
}
