import AppKit
import SwiftUI
import Foundation
import Testing
import FieldTestSupport
import Models
import Store
import Theme
import Scheduling
@testable import Reminders

@Suite(.serialized) @MainActor struct ReminderCandidateTests {
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Seoul")!; return c }
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 10))! }
    func fixture(_ run: (ReminderEditorModel, FileNoteStore, NoteID) throws -> Void) throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("candidate-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: root))
        let note = try store.create(NoteDraft(title: "원래 노트", body: "원문"))
        let date = now
        let model = try ReminderEditorModel(noteID: note.id, notes: store, calendar: calendar, now: { date })
        model.select(nil)
        try run(model, store, note.id)
    }
    @Test func listRowHeightAndTimeFont() throws {
        let theme = try Theme.bundled()
        #expect(theme.component(.scheduleRowHeight) == 42)
        #expect(theme.nsFont(.scheduleTime).pointSize == 11.5)
        #expect(theme.nsFont(.scheduleTime).familyName == theme.nsFont(.body).familyName)
    }

    @Test func listKeepsOnlyRemindersCompletedDuringThisPresentation() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, title: "연결", todo: TodoAnchor(line: 0, text: "연결"))
            let done = ScheduleItem(start: now, isCompleted: true)
            let event = ScheduleItem(start: now, end: now.addingTimeInterval(3600))
            try store.update(id) { $0.body = "[ ] 연결"; $0.schedules = [item, done, event] }
            model.reload()
            model.toggleCompleted(event.id)
            model.toggleCompleted(item.id)
            #expect(Set(model.listItems.map(\.id)) == [item.id, event.id])
            #expect(try store.load(id).body == "[x] 연결")
            model.toggleCompleted(item.id)
            #expect(try store.load(id).body == "[ ] 연결")
            try store.update(id) { $0.schedules.removeAll { $0.id == event.id } }
            model.toggleCompleted(item.id)
            #expect(model.listItems.map(\.id) == [item.id])
            #expect(try store.load(id).displayedSchedule(at: now) == nil)
            let reopened = try ReminderEditorModel(noteID: id, notes: store)
            #expect(reopened.listItems.isEmpty)
        }
    }

    @Test func listTimeWarnsUntilAnActionableItemIsCompleted() throws {
        try fixture { model, _, _ in
            var item = ScheduleItem(start: now.addingTimeInterval(-600), end: now)
            #expect(model.presentation(item).color == .text2)
            item.todo = TodoAnchor(line: 0, text: "회의")
            #expect(model.presentation(item).accessibilityLabel.hasSuffix("지남"))
            #expect(model.presentation(item).color == .warn)
            item.isCompleted = true
            #expect(model.presentation(item).color == .text2)
        }
    }

    @Test func alertMenuShowsTheCurrentDefaultAndSavesTheSelectedValue() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now)
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            model.displayOptions.alertDefaults.reminder = .minutes(60)
            let host = NSHostingView(rootView: ScheduleDetail(model: model, item: item, theme: try Theme.bundled()))
            let window = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless,
                                 backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            @MainActor func find(_ view: NSView) -> NSButton? {
                if let button = view as? NSButton, button.accessibilityLabel() == "알림" { return button }
                return view.subviews.lazy.compactMap(find).first
            }
            let button = try #require(find(host))
            let menu = try #require(button.menu)
            #expect(button.title == "기본(1시간 전)")
            #expect(menu.items.map(\.title) == ["기본(1시간 전)", "", "없음", "정시", "5분 전", "10분 전", "15분 전", "30분 전", "1시간 전", "1일 전"])
            #expect(menu.items[1].isSeparatorItem && menu.items[0].state == .on)
            menu.performActionForItem(at: 6)
            #expect(try store.load(id).schedules.first?.alert == .minutes(15))
            menu.performActionForItem(at: 0)
            #expect(try store.load(id).schedules.first?.alert == nil)
        }
    }

    @Test func externalAlertAppearsInOrderWithItsOwnCheckmark() throws {
        let popup = ValuePopup.alert(label: "알림", selection: .minutes(120), defaultLabel: "기본(15분 전)",
                                     theme: try Theme.bundled()) { _ in }
        let host = NSHostingView(rootView: popup)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                            styleMask: .borderless, backing: .buffered, defer: false)
        panel.contentView = host
        defer { panel.contentView = nil }
        host.layoutSubtreeIfNeeded()
        func button(in view: NSView) -> NSButton? {
            if let button = view as? NSButton { return button }
            return view.subviews.lazy.compactMap(button(in:)).first
        }
        let button = try #require(button(in: host))
        let menu = try #require(button.menu)
        #expect(button.title == "2시간 전")
        #expect(menu.items.suffix(3).map(\.title) == ["1시간 전", "2시간 전", "1일 전"])
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["2시간 전"])
        #expect(ScheduleAlert.minutes(2880).label == "2일 전" && ScheduleAlert.minutes(75).label == "75분 전")
    }

    @Test func scheduleFieldGeometry() throws {
        _ = FontRegistrar.registerBundledFonts()
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let theme = try Theme.bundled()
            try FieldGeometry.verifyHosted(NSHostingView(rootView: ScheduleDetail(model: model, item: item, theme: theme)),
                                           labels: ["제목"])
            let state = ScheduleDateSelection(selected: now, now: now, calendar: calendar)
            try FieldGeometry.verifyHosted(NSHostingView(rootView: ScheduleDatePicker(state: state, model: model, theme: theme)),
                                           labels: ["날짜를 입력하세요"])
        }
    }

    @Test func schedulePopoverDismissesOnExternalFocusAndFinishesTitleComposition() async throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("dismissal-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: root))
        let id = try store.create(NoteDraft(title: "원래 노트")).id
        _ = NSApplication.shared
        let item = ScheduleItem(start: now, title: "저장된 일정")
        try store.update(id) { $0.schedules = [item] }
        let before = try store.load(id)
        let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
        coordinator.allowsKeyWindows = false
        defer { coordinator.close() }
        let owner = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let anchor = try #require(owner.contentView)
        let other = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        var saves = 0
        coordinator.onSave = { _, _, _ in saves += 1 }
        @MainActor func openDraft() throws {
            try coordinator.show(id, anchor: anchor)
            let model = try #require(coordinator.model)
            model.select(item.id)
            model.input = "입력 중 내일 오후 3시"
            #expect(!model.candidates.isEmpty)
        }
        try openDraft()
        let popup = try #require(coordinator.contentView?.window)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: popup)
        #expect(coordinator.model != nil)
        // 캘린더와 알림 값 메뉴는 열릴 때 메뉴 창이 키 창이 된다.
        let menuWindow = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        menuWindow.level = .popUpMenu
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: menuWindow)
        #expect(coordinator.model != nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: other)
        #expect(coordinator.model == nil)

        try openDraft()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: owner)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(coordinator.model == nil)

        try openDraft()
        let fieldWindow = try #require(coordinator.contentView?.window)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let content = try #require(coordinator.contentView)
        @MainActor func input(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap { input(in: $0) }.first
        }
        let field = try #require(input(in: content))
        #expect(fieldWindow.makeFirstResponder(field))
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.setMarkedText("한", selectedRange: NSRange(location: 1, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.hasMarkedText())
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        #expect(!editor.hasMarkedText())
        #expect(coordinator.contentView == nil && coordinator.model == nil)
        let updated = try store.load(id)
        #expect(updated.body == before.body)
        #expect(updated.schedules.first?.title.contains("한") == true)
        #expect(saves > 0)
    }

    @Test func calendarPopupUsesSharedRowsAndKeepsTheSelectedID() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "회의")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let bridge = FakeCalendarBridge()
            model.calendarChoices = bridge.writableChoices(for:)
            model.destination = bridge.destination(for:)
            let theme = try Theme.bundled()
            let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: theme, close: {}))
            let window = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                 styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            @MainActor func calendarButton(in view: NSView) -> NSButton? {
                if let button = view as? NSButton, button.accessibilityLabel() == "캘린더" { return button }
                return view.subviews.lazy.compactMap(calendarButton).first
            }
            let button = try #require(calendarButton(in: host))
            let frame = button.convert(button.bounds, to: host)
            let outset = theme.component(.settingsNavHoverOutset)
            let contentStart = theme.space(.sp1) + 2 * theme.component(.scheduleInset) + theme.component(.iconLarge)
            #expect(frame.height == theme.component(.controlHeight))
            #expect(frame.minX + outset == contentStart)
            #expect(host.bounds.maxX - frame.maxX + outset == theme.space(.sp1) + theme.component(.scheduleInset))
            let menu = try #require(button.menu)
            let rows = menu.items.compactMap { $0.view as? PickerMenuRow }
            #expect(rows.count == 4 && rows.allSatisfy { $0.frame.height == 28 && $0.textFont.pointSize == 13 })
            #expect(menu.items.first { $0.title == "개인 일정" }?.state == .on)
            #expect(menu.items.filter(\.isSeparatorItem).allSatisfy { $0.view is MenuSeparatorView })
            menu.performActionForItem(at: menu.indexOfItem(withTitle: "업무"))
            #expect(try store.load(id).schedules.first?.pendingCalendarID == "work")
        }
    }

    @Test func detailRowCentersMatchTheirLabelsAndAccessories() throws {
        _ = NSApplication.shared
        _ = FontRegistrar.registerBundledFonts()
        try fixture { model, store, id in
            let midnight = calendar.startOfDay(for: now)
            let item = ScheduleItem(start: midnight, end: midnight.addingTimeInterval(3600), title: "정렬",
                                    todo: .init(line: 0, text: "원문"))
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: try Theme.bundled(), close: {}))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            let start = try #require(model.startField)
            let end = try #require(model.endField)
            let startRect = start.convert(start.bounds, to: host)
            let endRect = end.convert(end.bounds, to: host)
            let range = startRect.union(endRect)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: range))
            host.cacheDisplay(in: range, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / range.width
            let ink = (0..<bitmap.pixelsWide).filter { x in
                (0..<bitmap.pixelsHigh).contains { y in
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                    return color.alphaComponent * (1 - color.redComponent) > 0.29
                }
            }
            let startEdge = Int((startRect.width * scale).rounded())
            let endEdge = Int(((endRect.minX - range.minX) * scale).rounded())
            let separator = ink.filter { $0 >= startEdge && $0 < endEdge }
            let firstMark = try #require(separator.first)
            let lastMark = try #require(separator.last)
            let left = CGFloat(firstMark - startEdge) / scale
            let right = CGFloat(endEdge - lastMark - 1) / scale
            let gap = try Theme.bundled().space(.sp2)
            print("시간 범위 간격", left, right)
            #expect(left == gap && right == gap)
            let centers = model.previewCenters
            print("행 중심", centers)
            for (icon, label) in [("titleDot", "title"), ("clock", "~"), ("sun.max", "종일"), ("sun.max", "switch"),
                                  ("calendar", "calendarValue"), ("bell", "알림"), ("bell", "alertValue"),
                                  ("text.alignleft", "본문 1번째 줄")] {
                let first = try #require(centers[icon])
                let second = try #require(centers[label])
                #expect(abs(first - second) <= 0.5, "\(icon), \(label)")
            }
        }
    }

    @Test func timeFieldsUseNativeSegmentsAndLinkInBothDirections() throws {
        _ = NSApplication.shared
        _ = FontRegistrar.registerBundledFonts()
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "회의")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let theme = try Theme.bundled()
            let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: theme, close: {}))
            let size = host.fittingSize
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            let start = try #require(model.startField)
            let end = try #require(model.endField)
            #expect(start.nextValidKeyView === end && end.previousValidKeyView === start)
            #expect(size.width == 280)
            let title = try #require(FieldGeometry.fields(in: host).first)
            for field: NSControl in [title, start, end] {
                let rect = field.convert(field.bounds, to: host)
                let cap = rect.minY + field.firstBaselineOffsetFromTop - (field.font?.capHeight ?? 0) / 2
                let center: CGFloat = field === title ? 52 : 82
                print("상세 정렬", field.accessibilityLabel() ?? "", rect, cap, center)
                #expect(abs(cap - center) <= 0.5)
                #expect(host.bounds.contains(rect))
            }
            for field in [start, end] {
                #expect(field.locale?.identifier == ScheduleDateSelection.displayLocale.identifier)
                #expect(field.locale?.language.languageCode == "ko")
                #expect(field.datePickerStyle == .textField && field.datePickerElements == .hourMinute)
                #expect(!field.isBordered && !field.isBezeled && !field.drawsBackground && field.font?.pointSize == 13)
            }
            model.showDates()
            model.tabFromDate(backward: false)
            #expect(model.datePicker == nil && model.selectedID == item.id)
            let later = now.addingTimeInterval(1800)
            start.dateValue = later
            start.sendAction(start.action, to: start.target)
            #expect(try store.load(id).schedules.first?.end == later.addingTimeInterval(3600))
            end.dateValue = now
            end.sendAction(end.action, to: end.target)
            #expect(model.error != nil)
            #expect(try store.load(id).schedules.first?.end == later.addingTimeInterval(3600))
            end.dateValue = later.addingTimeInterval(7200)
            end.sendAction(end.action, to: end.target)
            #expect(model.error == nil)
            #expect(try store.load(id).schedules.first?.end == end.dateValue)
        }
    }

    @Test func inlineDateInputCommitsCancelsAndMovesFocusInBothDirections() async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("inline-date-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: directory))
        let id = try store.create(NoteDraft(title: "날짜")).id
        let date = now
        let model = try ReminderEditorModel(noteID: id, notes: store, calendar: calendar, now: { date })
        let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "날짜")
        try store.update(id) { $0.schedules = [item] }
        model.reload()
        model.select(item.id)
        let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: try Theme.bundled(), close: {}))
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        @MainActor func settle() async throws { try await Task.sleep(for: .milliseconds(220)) }
        @MainActor func open() async throws -> NSTextView {
            model.showDates()
            try await settle()
            let field = try #require(FieldGeometry.fields(in: host).first { $0.accessibilityLabel() == "날짜를 입력하세요" })
            return try #require(field.currentEditor() as? NSTextView)
        }
        try await settle()
        let first = try await open()
        first.doCommand(by: #selector(NSResponder.moveDown(_:)))
        #expect(model.datePicker?.quickIndex == 1)
        first.doCommand(by: #selector(NSResponder.moveUp(_:)))
        #expect(model.datePicker?.quickIndex == 0)
        first.insertText("내일", replacementRange: NSRange(location: 0, length: 0))
        first.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(model.datePicker == nil && calendar.component(.day, from: model.start) == 19)
        try await settle()
        try await open().doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(model.datePicker == nil && model.selectedID == item.id)
        try await settle()
        try await open().doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await settle()
        #expect(model.datePicker == nil && window.firstResponder === model.startField)
        try await open().doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        try await settle()
        let title = try #require(FieldGeometry.fields(in: host).first { $0.accessibilityLabel() == "제목" })
        #expect(model.datePicker == nil && title.currentEditor() === window.firstResponder)
    }

    @Test func clockPeriodActionAndNativeKeysPreserveEventDuration() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "시각")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let theme = try Theme.bundled()
            let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: theme, close: {}))
            let window = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.contentView = host
            defer { window.makeFirstResponder(nil); window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            let start = try #require(model.startField)
            let parts = start.segments
            #expect(parts.map(\.part) == [.period, .hour, .minute])
            let period = try #require(parts.first?.ink)
            @MainActor func key(_ code: UInt16, _ text: String, backward: Bool = false) throws {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: backward ? .shift : [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
                start.keyDown(with: event)
            }
            window.makeFirstResponder(start)
            #expect(start.pressSegment(at: period.midX) == .period)
            #expect(start.selected == .period && calendar.component(.hour, from: model.start) == 22)
            try key(48, "\t")
            #expect(start.selected == .hour)
            try key(19, "2")
            #expect(calendar.component(.hour, from: model.start) == 14)
            try key(126, "\u{f700}")
            #expect(calendar.component(.hour, from: model.start) == 15)
            try key(48, "\t")
            #expect(start.selected == .minute)
            try key(126, "\u{f700}")
            #expect(calendar.component(.minute, from: model.start) == 1)
            try key(48, "\u{19}", backward: true)
            #expect(start.selected == .hour)
            try key(123, "\u{f702}")
            #expect(start.selected == .period)
            try key(126, "\u{f700}")
            #expect(calendar.component(.hour, from: model.start) == 3)
            #expect(start.pressSegment(at: period.midX) == .period)
            #expect(calendar.component(.hour, from: model.start) == 15)
            let saved = try #require(store.load(id).schedules.first)
            #expect(saved.start == model.start && saved.end?.timeIntervalSince(saved.start) == 3600)
            try key(48, "\t")
            try key(48, "\t")
            try key(48, "\t")
            let end = try #require(model.endField)
            #expect(window.firstResponder === end && end.selected == .period)
            let back = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: "\u{19}", charactersIgnoringModifiers: "\u{19}", isARepeat: false, keyCode: 48))
            end.keyDown(with: back)
            #expect(window.firstResponder === start && start.selected == .minute)
            try key(126, "\u{f700}")
            #expect(calendar.component(.minute, from: model.start) == 2)
        }
    }

    @Test func clickingVisibleClockDigitsEditsThatNativeSegment() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "시각")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            let theme = try Theme.bundled()
            let host = NSHostingView(rootView: ReminderEditorView(model: model, theme: theme, close: {}))
            let window = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.contentView = host
            defer { window.makeFirstResponder(nil); window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            let start = try #require(model.startField)
            let twoDigitWidth = start.intrinsicContentSize.width
            let inset = theme.shape(.borderWidth)
            @MainActor func click(_ part: ScheduleClockPart) throws {
                let segment = try #require(start.segments.first { $0.part == part })
                let point = start.convert(CGPoint(x: segment.ink.midX, y: start.bounds.midY), to: nil)
                let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                start.mouseDown(with: click)
                #expect(window.firstResponder === start && start.selected == part)
            }
            @MainActor func key(_ code: UInt16, _ text: String) throws {
                let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
                start.keyDown(with: event)
            }
            try click(.hour)
            try key(20, "3")
            #expect(calendar.component(.hour, from: model.start) == 3)
            #expect(start.intrinsicContentSize.width < twoDigitWidth)
            let period = try #require(start.segments.first { $0.part == .period })
            let hour = try #require(start.segments.first { $0.part == .hour })
            let backgroundGap = hour.ink.minX - period.ink.maxX
            let visibleGap = backgroundGap + 2 * inset
            #expect(abs(backgroundGap - 3) < 0.001)
            #expect(abs(visibleGap - 5) < 0.001)
            try click(.minute)
            try key(126, "\u{f700}")
            #expect(calendar.component(.minute, from: model.start) == 1)
            try click(.hour)
            try key(126, "\u{f700}")
            #expect(calendar.component(.hour, from: model.start) == 4)
            // 다른 필드를 거쳐 다시 누를 때도 마지막에 편집했던 칸과 클릭한 칸이 다를 수 있다.
            try click(.minute)
            let end = try #require(model.endField)
            window.makeFirstResponder(end)
            try click(.hour)
            try key(126, "\u{f700}")
            #expect(calendar.component(.hour, from: model.start) == 5 && calendar.component(.minute, from: model.start) == 1)
            try click(.period)
            #expect(calendar.component(.hour, from: model.start) == 17)
            #expect(model.end.timeIntervalSince(model.start) == 3600)
        }
    }

    @Test func schedulePopoverOutsideClickDismissesWhileInsideClickKeepsDraft() throws {
        try fixture { _, store, id in
            let item = ScheduleItem(start: now, title: "기존 일정")
            try store.update(id) { $0.schedules = [item] }
            _ = NSApplication.shared
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            coordinator.allowsKeyWindows = false
            defer { coordinator.close() }
            let owner = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            try coordinator.show(id, anchor: try #require(owner.contentView))
            let popup = try #require(coordinator.contentView?.window)
            coordinator.model?.input = "입력 중 내일"
            @MainActor func click(_ window: NSWindow) throws {
                // 이 앱의 창 번호를 대상으로 로컬 모니터를 거치는 오른쪽 누름을 보낸다.
                let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 1, y: 1),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                NSApp.sendEvent(event)
            }
            try click(popup)
            #expect(coordinator.model?.input == "입력 중 내일")
            try click(owner)
            #expect(coordinator.model == nil)
            #expect(try store.load(id).schedules == [item])
        }
    }

    /// 점 단추(뒤집힌 좌표) 아래에 열고, 날짜 고르기를 펼치고 접는 동안 위쪽은 제자리에 둔 채 dur 동안 늘고 준다.
    /// 날짜 고르기를 펼치거나 종일을 바꾸는 순간 날짜 칸과 종일 스위치가 다른 자리에서 날아오지 않는다.
    @Test func scheduleRowsDoNotFlyWhenLayoutChanges() async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("fly-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: directory))
        let id = try store.create(NoteDraft(title: "날짜")).id
        let item = ScheduleItem(start: now, title: "날짜")
        try store.update(id) { $0.schedules = [item] }
        let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
        let owner = NSPanel(contentRect: CGRect(x: 300, y: 800, width: 200, height: 100),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        defer { coordinator.close(); owner.orderOut(nil) }
        owner.alphaValue = 0
        owner.orderFront(nil)
        let dot = NSButton(frame: CGRect(x: 90, y: 40, width: 20, height: 20))
        owner.contentView?.addSubview(dot)
        try coordinator.show(id, anchor: dot, selectedID: item.id)
        await waitOnMain(0.4)
        let root = try #require(coordinator.contentView)
        let model = try #require(coordinator.model)
        /// 띠 안에서 바탕보다 어두운 픽셀의 범위.
        @MainActor func ink(x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>, below level: CGFloat) throws -> [Int] {
            let bitmap = try #require(root.bitmapImageRepForCachingDisplay(in: root.bounds))
            root.cacheDisplay(in: root.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / root.bounds.width
            var box = [Int.max, -1, Int.max, -1]
            for py in Int(y.lowerBound * scale)..<Int(y.upperBound * scale) {
                for px in Int(x.lowerBound * scale)..<Int(x.upperBound * scale)
                where (bitmap.colorAt(x: px, y: py)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < level {
                    box = [min(box[0], px), max(box[1], px), min(box[2], py), max(box[3], py)]
                }
            }
            return box
        }
        let dayBand = (x: CGFloat(30)...CGFloat(130), y: CGFloat(60)...CGFloat(100))
        let resting = try ink(x: dayBand.x, y: dayBand.y, below: 0.4)
        for open in [true, false] {
            if open { model.showDates() } else { model.datePicker = nil }
            for _ in 0..<8 {
                await waitOnMain(0.012)
                #expect(try ink(x: dayBand.x, y: dayBand.y, below: 0.4) == resting, "날짜 \(open)")
            }
        }
        // 종일 스위치: 켜고 끄는 동안 세로 자리는 그대로다(색과 손잡이만 움직인다).
        let switchBand = (x: CGFloat(240)...CGFloat(272), y: CGFloat(95)...CGFloat(125))
        let rows = try ink(x: switchBand.x, y: switchBand.y, below: 0.97)
        for value in [true, false] {
            model.setAllDay(value)
            for _ in 0..<8 {
                await waitOnMain(0.012)
                let box = try ink(x: switchBand.x, y: switchBand.y, below: 0.97)
                #expect(box[2] == rows[2] && box[3] == rows[3], "종일 \(value) \(box) / \(rows)")
            }
        }
    }

    @Test func schedulePopoverOpensBelowTheDotAndResizesSmoothly() async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("popover-size-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: directory))
        let id = try store.create(NoteDraft(title: "크기")).id
        let item = ScheduleItem(start: now, title: "크기")
        try store.update(id) { $0.schedules = [item] }
        let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
        let owner = NSPanel(contentRect: CGRect(x: 300, y: 800, width: 200, height: 100),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        defer { coordinator.close(); owner.orderOut(nil) }
        owner.alphaValue = 0
        owner.orderFront(nil)
        let dot = NSButton(frame: CGRect(x: 90, y: 40, width: 20, height: 20))
        #expect(dot.isFlipped)
        owner.contentView?.addSubview(dot)
        try coordinator.show(id, anchor: dot, selectedID: item.id)
        await waitOnMain(0.4)
        let window = try #require(coordinator.contentView?.window)
        let root = try #require(coordinator.contentView)
        let model = try #require(coordinator.model)
        let anchor = owner.convertToScreen(dot.convert(dot.bounds, to: nil))
        #expect(window.frame.maxY <= anchor.minY + 1, "\(window.frame) / \(anchor)")
        let title = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "제목" })
        func titleTop() -> CGFloat { window.convertToScreen(title.convert(title.bounds, to: nil)).maxY }
        let top = window.frame.maxY
        let resting = titleTop()
        let closed = window.frame.height
        for open in [true, false] {
            if open { model.showDates() } else { model.datePicker = nil }
            var heights: Set<CGFloat> = []
            for _ in 0..<30 {
                await waitOnMain(0.012)
                heights.insert(window.frame.height)
                #expect(abs(window.frame.maxY - top) < 0.5)
                #expect(abs(titleTop() - resting) < 0.5)
            }
            // 처음과 끝 말고도 중간 높이를 거친다.
            #expect(heights.count > 3, "\(open) \(heights.sorted())")
            #expect(open ? window.frame.height > closed : window.frame.height == closed)
        }
    }

    /// 메인 큐를 거쳐 기다린다.
    private func waitOnMain(_ seconds: Double) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { continuation.resume() }
        }
    }

    @Test func clickingTheOpeningControlAgainClosesInsteadOfReopening() async throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(), isDirectory: true).appendingPathComponent("reclick-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try FileNoteStore(location: .isolated(notesDirectory: root))
        let id = try store.create(NoteDraft(title: "원래 노트")).id
        do {
            let item = ScheduleItem(start: now, title: "기존 일정")
            try store.update(id) { $0.schedules = [item] }
            _ = NSApplication.shared
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            coordinator.allowsKeyWindows = false
            defer { coordinator.close() }
            let owner = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let anchor = CountingAnchor(frame: NSRect(x: 10, y: 10, width: 20, height: 20))
            owner.contentView?.addSubview(anchor)
            @MainActor func press(_ window: NSWindow, at point: NSPoint) throws {
                let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                NSApp.sendEvent(event)
            }
            // 연 점을 다시 누르면 닫히고, 누름은 점에 닿지 않아 다시 열리지 않는다.
            try coordinator.show(id, anchor: anchor, selectedID: item.id)
            try press(owner, at: NSPoint(x: 20, y: 20))
            #expect(coordinator.model == nil)
            #expect(anchor.presses == 0)

            // 날짜 단추를 다시 누르면 날짜 고르기만 닫히고 다시 열리지 않는다.
            try coordinator.show(id, anchor: anchor, selectedID: item.id)
            let model = try #require(coordinator.model)
            let popup = try #require(coordinator.contentView?.window)
            let closedSize = popup.frame.size
            model.showDates()
            try await Task.sleep(for: .milliseconds(100))
            let region = try #require(model.pickerContent)
            #expect(region.window === popup && popup.childWindows?.isEmpty != false)
            #expect(popup.frame.width == closedSize.width && popup.frame.height > closedSize.height)
            let openHeight = popup.frame.height
            let state = try #require(model.datePicker)
            state.choosingMonth = true
            try await Task.sleep(for: .milliseconds(220))
            #expect(popup.frame.height > closedSize.height && popup.frame.height < openHeight)
            state.choosingMonth = false
            try await Task.sleep(for: .milliseconds(220))
            #expect(popup.frame.height == openHeight)
            let root = try #require(popup.contentView)
            let field = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "날짜를 입력하세요" })
            #expect(field.font?.pointSize == 13)
            let dateButton = try #require(model.pickerAnchor)
            try press(popup, at: dateButton.convert(NSPoint(x: 5, y: 5), to: nil))
            #expect(model.datePicker == nil)
            try await Task.sleep(for: .milliseconds(100))
            #expect(popup.frame.size == closedSize)
            model.showDates()
            try await Task.sleep(for: .milliseconds(220))
            let inside = try #require(model.pickerContent)
            @MainActor func secondaryPress(at point: NSPoint) throws {
                let event = try #require(NSEvent.mouseEvent(with: .otherMouseDown, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: popup.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1))
                NSApp.sendEvent(event)
            }
            try secondaryPress(at: inside.convert(NSPoint(x: 1, y: 1), to: nil))
            #expect(model.datePicker != nil)
            try secondaryPress(at: .zero)
            #expect(model.datePicker == nil)
            #expect(coordinator.model != nil)
        }
    }

    @Test func singleTimeOffersHourEventAndReminderAndArrowsChoose() throws {
        try fixture { model, store, id in
            model.input = "윤부일 내일 2pm"
            #expect(model.candidates.map(\.kind) == [.event, .reminder])
            #expect(model.candidates[0].end!.timeIntervalSince(model.candidates[0].start) == 3600)
            #expect(model.candidates.allSatisfy { $0.title == "윤부일" })
            #expect(!model.expressionRanges.isEmpty)
            model.moveCandidate(1); #expect(model.candidateIndex == 1)
            model.moveCandidate(1); #expect(model.candidateIndex == 1)
            #expect(model.submitCandidate())
            let note = try store.load(id)
            #expect(note.schedules.count == 1 && note.schedules[0].kind == .reminder)
            #expect(note.body == "원문" && note.title == "원래 노트")
        }
    }
    @Test func rangesOfferOneEventAndDatesOfferAllDayAndReminder() throws {
        try fixture { model, _, _ in
            model.input = "회의 내일 2pm~4pm"
            #expect(model.candidates.count == 1 && model.candidates.first?.kind == .event)
            model.input = "휴가 내일"
            #expect(model.candidates.map(\.kind) == [.event, .reminder])
            #expect(model.candidates.allSatisfy { $0.isDateOnly })
            #expect(model.candidates[0].start == calendar.startOfDay(for: model.candidates[0].start))
            #expect(calendar.dateComponents([.day], from: model.candidates[0].start, to: model.candidates[0].end!).day == 1)
            model.input = "휴가 2026년 11월 20일~2026년 11월 22일"
            #expect(model.candidates.count == 1)
            #expect(calendar.component(.day, from: model.candidates[0].end!) == 23)
        }
    }
    @Test func selectingThenReturningUpdatesSameItemAndRetainsLink() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now.addingTimeInterval(3600), title: "회의", link: .init(localID: "a", externalID: "b", kind: .reminder))
            try store.update(id) { $0.schedules = [item, ScheduleItem(start: now.addingTimeInterval(7200), title: "보존")] }
            model.reload(); model.select(item.id)
            #expect(model.input.contains("회의 2026년 11월 18일 오전 11:00"))
            #expect(model.candidateIndex == 1)
            model.input = "수정 내일 3pm"
            var request: Bool?
            model.onSave = { _, _, creates in request = creates }
            #expect(model.submitCandidate())
            let values = try store.load(id).schedules
            #expect(values.count == 2 && values[0].id == item.id && values[0].link == item.link)
            #expect(values[0].title == "수정" && values[1].title == "보존")
            #expect(request == false)
            model.select(item.id); model.candidateIndex = 0
            #expect(model.submitCandidate()); #expect(request == true)
        }
    }
    @Test func allDaySelectionRoundTripsAndCompletionChangesLinkedTodo() throws {
        try fixture { model, store, id in
            model.input = "휴가 내일"; #expect(model.submitCandidate())
            let item = try #require(store.load(id).schedules.first)
            model.select(item.id); #expect(model.submitCandidate())
            #expect(try store.load(id).schedules[0].value == item.value)
            let todo = ScheduleItem(start: now, title: "할 일", todo: .init(line: 0, text: "할 일"))
            try store.update(id) { $0.body = "[ ] 할 일"; $0.schedules.append(todo) }
            model.reload(); model.toggleCompleted(todo.id)
            #expect(try store.load(id).body == "[x] 할 일")
            model.toggleCompleted(todo.id); #expect(try store.load(id).body == "[ ] 할 일")
            model.select(todo.id); #expect(model.remove())
            #expect(try store.load(id).schedules.last?.isDeleted == true)
        }
    }
    @Test func metadataDoesNotRequestAccessAndUsesLinkedTargetOrFallback() throws {
        let bridge = FakeCalendarBridge()
        let event = ScheduleItem(start: now, end: now.addingTimeInterval(3600))
        let reminder = ScheduleItem(start: now)
        #expect(bridge.destination(for: event)?.name == "개인 일정")
        #expect(bridge.destination(for: reminder)?.color != nil)
        var linked = reminder; linked.link = .init(localID: "list", externalID: nil, kind: .reminder)
        bridge.linkedDestinations["list"] = .init(name: "업무")
        #expect(bridge.destination(for: linked)?.name == "업무")
        #expect(bridge.destination(for: linked)?.color == nil)
        bridge.isAllowed = false
        #expect(bridge.destination(for: event) == nil && bridge.destination(for: reminder) == nil)
        #expect(bridge.authorizationRequests.isEmpty && bridge.authorizationPromptAttempts.isEmpty)
        #expect(bridge.reads == 0 && bridge.saves == 0)
        #expect(ScheduleMarker.fallback(for: .event) == .text)
        #expect(ScheduleMarker.fallback(for: .reminder) == .text2)
    }
    @Test func existingTitleContainingADateDoesNotReplaceItsScheduledDate() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now.addingTimeInterval(3600), title: "내일 할 일을 검토")
            try store.update(id) { $0.schedules = [item] }
            model.reload(); model.select(item.id)
            #expect(model.submitCandidate())
            let saved = try store.load(id).schedules[0]
            #expect(saved.start == item.start && saved.title == item.title && saved.id == item.id)
        }
    }
    @Test(arguments: ["윤부일 내일 2pm", "내일 윤부일 2pm", "윤부일 내일 2pm~4pm", "윤부일 내일"])
    func candidateTitlesUseRemainingInputForEveryKind(input: String) throws {
        try fixture { model, _, _ in
            model.input = input
            #expect(!model.candidates.isEmpty)
            #expect(model.candidates.allSatisfy { $0.title == "윤부일" })
        }
    }
    @Test func dateOnlyInputFallsBackToNoteTitleThenBodyAndPersistsThatTitle() throws {
        try fixture { model, store, id in
            model.input = "내일 2pm"
            #expect(model.candidates.allSatisfy { $0.title == "원래 노트" })
            model.chooseCandidate(1)
            #expect(model.submitCandidate())
            #expect(try store.load(id).schedules.last?.title == "원래 노트")
            try store.update(id) { $0.title = ""; $0.body = "본문 첫 줄\n사용하지 않는 둘째 줄" }
            model.input = "내일 3pm"
            #expect(model.candidates.allSatisfy { $0.title == "본문 첫 줄" })
            #expect(model.submitCandidate())
            #expect(try store.load(id).schedules.last?.title == "본문 첫 줄")
            try store.update(id) { $0.body = "+ ### 제목 토글" }
            model.input = "내일 5pm"
            #expect(model.candidates.first?.title == "제목 토글")
            try store.update(id) { $0.body = "" }
            model.input = "내일 4pm"
            #expect(model.candidates.allSatisfy { $0.title.isEmpty })
        }
    }
    @Test func candidateAccessibilityHasKindTitleAndSharedTimeInThatOrder() throws {
        try fixture { model, _, _ in
            model.input = "윤부일 내일 2pm"
            let labels = model.candidates.map { model.presentation($0).accessibilityLabel(title: $0.title) }
            #expect(labels == ["일정 윤부일 내일 오후 2:00~3:00", "리마인더 윤부일 내일 오후 2:00"])
            model.displayOptions.dateFormat = .absolute
            #expect(model.presentation(model.candidates[0]).accessibilityLabel(title: "윤부일") == "일정 윤부일 11월 19일 오후 2:00~3:00")
        }
    }
    @Test func pickerNavigatesWeeksMonthsAndCommitsParsedDayToOriginalItem() throws {
        try fixture { model, store, id in
            let item = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "회의")
            try store.update(id) { $0.schedules = [item] }
            model.reload()
            model.select(item.id)
            model.showDates()
            let picker = try #require(model.datePicker)
            #expect(calendar.component(.weekday, from: picker.week) == 1)
            picker.scrollWeeks(3)
            #expect(calendar.component(.month, from: picker.week) == 12)
            picker.choosingMonth = true
            picker.moveHeader(1)
            #expect(calendar.component(.year, from: picker.month) == 2027)
            #expect(calendar.component(.weekday, from: picker.quickDay(2)) == 2)
            picker.input = "다음 주 금요일"
            model.applyExpression(try #require(picker.parse()))
            let saved = try #require(store.load(id).schedules.first)
            #expect(saved.id == item.id && saved.end!.timeIntervalSince(saved.start) == 3600)
            #expect(calendar.component(.weekday, from: saved.start) == 6 && calendar.component(.hour, from: saved.start) == 10)
        }
    }
    @Test func emptyPastAndDeletedItemCannotCreateAccidentally() throws {
        try fixture { model, store, id in
            model.input = "날짜 없는 글"; #expect(model.candidates.isEmpty && !model.submitCandidate())
            model.input = "2026년 11월 17일 3pm"; #expect(model.candidates.isEmpty)
            model.input = "내일 3pm"; #expect(model.submitCandidate())
            let item = try #require(store.load(id).schedules.first)
            model.select(item.id)
            try store.update(id) { $0.schedules = [] }
            #expect(!model.submitCandidate())
            #expect(try store.load(id).schedules.isEmpty)
        }
    }
}

private final class CountingAnchor: NSView {
    var presses = 0
    override func mouseDown(with event: NSEvent) { presses += 1 }
}
