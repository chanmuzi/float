import AppKit
import Models
import Testing
import Theme
@testable import Editor

@MainActor @Suite struct ScheduleLineMarkerTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    func markers(_ note: Note, after seconds: TimeInterval = 0) -> [Int: ScheduleLineMarker] {
        ScheduleLineMarker.markers(in: note, now: now.addingTimeInterval(seconds), options: .init(), calendar: .current)
    }

    @Test func activeSourcesGroupByLineAndKeepOverdueRemindersInWarn() throws {
        let source = InlineScheduleSource(line: 0, text: "약속")
        let reminder = ScheduleItem(start: now.addingTimeInterval(1200), imminentLeadMinutes: .ten, inlineSource: source)
        var event = reminder
        event.id = "event"
        event.start = now.addingTimeInterval(3000)
        event.end = event.start.addingTimeInterval(300)
        var note = Note(id: .make(), body: "약속", schedules: [event, reminder], created: now, modified: now)
        #expect(markers(note).count == 1)
        #expect(markers(note)[0]?.selectedID == nil)
        #expect(markers(note)[0]?.isWarning == false)
        #expect(markers(note, after: 600)[0]?.isWarning == true)
        #expect(markers(note, after: 1200)[0]?.isWarning == true)
        note.schedules[1].isCompleted = true
        #expect(markers(note)[0]?.selectedID == event.id)
        note.body = "새 줄\n약속"
        #expect(markers(note)[1]?.selectedID == event.id)
        note.schedules[0].isDeleted = true
        #expect(markers(note).isEmpty)
        for line: Int? in [nil, -1, 9, 0] {
            var stale = reminder
            stale.inlineSource?.line = line
            note.schedules = [stale]
            #expect(markers(note).isEmpty)
        }
    }

    @Test func laterWarningControlsTheDotAndItsLabel() {
        let source = InlineScheduleSource(line: 0, text: "약속")
        let ended = ScheduleItem(start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600), inlineSource: source)
        var note = Note(id: .make(), body: "약속", schedules: [ended], created: now, modified: now)
        #expect(markers(note)[0]?.isWarning == false)
        note.schedules.append(ScheduleItem(start: now.addingTimeInterval(-600), inlineSource: source))
        #expect(markers(note)[0]?.isWarning == true)
        #expect(markers(note)[0]?.label.contains("지남") == true)
        note.schedules[1].isCompleted = true
        #expect(markers(note)[0]?.isWarning == false)
    }

    @Test func firstFragmentKeepsItsButtonSelectionAndFolding() throws {
        let text = "+ 묶음\n\t[ ] " + String(repeating: "긴 본문 ", count: 12)
        let harness = try EditorHarness(text, width: 240)
        let editor = harness.editor
        editor.view.layoutSubtreeIfNeeded()
        let source = InlineScheduleSource(line: 1, text: text.components(separatedBy: "\n")[1])
        let item = ScheduleItem(start: now, inlineSource: source)
        let note = Note(id: .make(), body: text, schedules: [item], created: now, modified: now)
        let selection = NSRange(location: 2, length: 1)
        editor.selectedRange = selection
        let height = editor.contentHeight
        editor.setScheduleMarkers(markers(note))
        let controller = editor.controller
        let button = try #require(controller.scheduleButtons[1])
        let first = try #require(controller.textPoint(forLine: 1))
        let gutter = try #require(controller.gutterPoint(forLine: 1))
        #expect(button.frame.midY == first.y && button.frame.midY == gutter.y)
        #expect(button.frame.size == CGSize(width: 20, height: 20))
        #expect(controller.textView.textContainerOrigin.x + controller.textContainer.size.width == button.frame.maxX)
        #expect(editor.contentHeight > harness.theme.lineHeight(.body) * 3)
        #expect(button.accessibilityRole() == .button)
        #expect(button.accessibilityLabel() == markers(note)[1]?.label)
        var opened: String?
        editor.onOpenSchedule = { id, _ in opened = id }
        button.openSchedule()
        #expect(opened == item.id)
        #expect(editor.selectedRange == selection)
        #expect(controller.textView.textStorage?.string == text && editor.text == text)
        editor.foldedLines = [0]
        #expect(button.isHidden)
        editor.foldedLines = []
        #expect(!button.isHidden)
        editor.setScheduleMarkers([:])
        #expect(button.superview == nil && editor.contentHeight == height)
    }

    @Test func onlyTheMarkedParagraphWrapsEarlierAndRestoresItsWidth() throws {
        let line = String(repeating: "가", count: 80)
        let harness = try EditorHarness(line + "\n" + line, width: 240)
        let controller = harness.controller
        func firstFragmentLength(_ index: Int) throws -> Int {
            let base = controller.contentStorage.documentRange.location
            let start = try #require(controller.contentStorage.location(base, offsetBy: controller.document.lines[index].start))
            controller.layoutManager.ensureLayout(for: controller.layoutManager.documentRange)
            let fragment = try #require(controller.layoutManager.textLayoutFragment(for: start)?.textLineFragments.first)
            return fragment.characterRange.length
        }
        let full = try firstFragmentLength(0)
        let source = InlineScheduleSource(line: 1, text: line)
        let note = Note(id: .make(), body: harness.editor.text, schedules: [ScheduleItem(start: now, inlineSource: source)],
                        created: now, modified: now)
        harness.editor.setScheduleMarkers(markers(note))
        #expect(try firstFragmentLength(0) == full)
        #expect(try firstFragmentLength(1) < full)
        harness.editor.setScheduleMarkers([:])
        #expect(try firstFragmentLength(1) == full)
    }
}
