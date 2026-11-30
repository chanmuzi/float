import Foundation
import Models
import MarkdownSyntax

/// 같은 줄의 활성 예정을 점 하나로 묶고 각 예정의 이름과 상태를 읽어 준다.
package struct ScheduleLineMarker: Equatable {
    package let text: String
    package let selectedID: String?
    package let isWarning: Bool
    package let label: String

    package static func markers(in note: Note, now: Date, options: NoteDisplayOptions,
                                calendar: Calendar) -> [Int: Self] {
        let active = note.schedules.filter { !$0.isDeleted && !$0.isCompleted && $0.inlineSource?.line != nil }
        guard !active.isEmpty else { return [:] }
        let document = MarkdownDocument(note.body)
        let valid = active.filter {
            guard let source = $0.inlineSource, let line = source.line, document.lines.indices.contains(line) else { return false }
            return document.lines[line].continuationOf == nil && document.blockSource(at: line) == source.text
        }
        var timeOptions = options
        timeOptions.reminder = .time
        return Dictionary(grouping: valid, by: { $0.inlineSource!.line! }).mapValues { group in
            let first = group[0]
            let displays = group.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map { item in
                let display = ReminderPresentation(item: item, now: now, options: timeOptions, calendar: calendar)
                return (status: display.status, label: display.accessibilityLabel(title: item.title))
            }
            return Self(text: first.inlineSource!.text, selectedID: group.count == 1 ? first.id : nil,
                        isWarning: displays.contains { $0.status.isWarning }, label: displays.map(\.label).joined(separator: ", "))
        }
    }
}
