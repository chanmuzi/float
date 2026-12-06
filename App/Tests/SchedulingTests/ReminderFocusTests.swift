import AppKit
import Testing
import FieldTestSupport
import Models
import Scheduling
import Theme
@testable import Reminders

extension ReminderCandidateTests {
    @Test func scheduleFocusLoop() throws {
        try fixture { _, store, id in
            let item = ScheduleItem(start: now, title: "야세 신발 보러 성수 방문 출발")
            let event = ScheduleItem(start: now, end: now.addingTimeInterval(3600), title: "일정")
            try store.update(id) { $0.schedules = [item, event] }
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            let bridge = FakeCalendarBridge()
            coordinator.calendarChoices = bridge.writableChoices(for:)
            let owner = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            defer { coordinator.close(); owner.orderOut(nil) }
            owner.alphaValue = 0
            owner.orderBack(nil)
            let anchor = try #require(owner.contentView)
            for passive in [true, false] {
                coordinator.allowsKeyWindows = !passive
                try coordinator.show(id, anchor: anchor, selectedID: passive ? item.id : nil)
                settle()
                let root = try #require(coordinator.contentView)
                let window = try #require(root.window)
                window.appearance = NSAppearance(named: .aqua)
                let model = try #require(coordinator.model)
                #expect(window.firstResponder === window)
                if !passive {
                    let initial = try sample(root, at: CGPoint(x: 145, y: 57))
                    try tab(window)
                    settle()
                    try tab(window)
                    settle()
                    #expect(try sample(root, at: CGPoint(x: 145, y: 57)) < initial - 0.015)
                    model.select(event.id)
                    settle()
                }
                #expect(window.firstResponder === window)
                let title = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "제목" })
                #expect(title.currentEditor() == nil)
                if let frame = window.contentView?.superview { verifyRings(in: frame) }
                let times = passive ? ["시작"] : ["시작", "끝"]
                let fields = ["제목", "날짜"] + times.flatMap { name in ["period", "hour", "minute"].map { name + $0 } }
                    + ["종일", "캘린더", "알림"]
                @MainActor func readBackgrounds() throws -> [String: CGFloat] {
                    var samples: [String: CGFloat] = [:]
                    @MainActor func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap { views(in: $0) } }
                    let buttons = views(in: root).compactMap { $0 as? NSButton }
                    for name in ["날짜", "종일", "캘린더", "알림"] {
                        let control = try #require(name == "날짜" ? model.pickerAnchor : buttons.first { $0.accessibilityLabel() == name })
                        let frame = control.convert(control.bounds, to: root)
                        // 글리프와 손잡이를 피해서 바탕 안쪽 한 점을 읽는다.
                        let x = name == "종일" ? frame.maxX - 6 : frame.minX + 3
                        samples[name] = try sample(root, at: CGPoint(x: x, y: frame.midY))
                    }
                    return samples
                }
                let initialColors = try readBackgrounds()
                @MainActor func inspect(_ expected: String, backward: Bool) throws {
                    try tab(window, backward: backward)
                    settle()
                    let responder = try #require(window.firstResponder as? NSView)
                    var ancestor: NSView? = responder
                    while let view = ancestor {
                        #expect(view.focusRingType == .none, "\(expected) \(type(of: view))")
                        ancestor = view.superview
                    }
                    let frame = responder.convert(responder.bounds, to: root)
                    let actual: String
                    if let editor = responder as? NSTextView, editor === title.currentEditor() {
                        actual = "제목"
                        #expect(editor.selectedRange().length == 0)
                        if passive || window.isKeyWindow {
                            let editing = try #require(editor as? ThinCaretFieldEditor)
                            #expect(editing.caret?.isActive == true)
                        }
                    } else if let date = FieldGeometry.fields(in: root).first(where: { $0.accessibilityLabel() == "날짜를 입력하세요" }), date.currentEditor() === responder {
                        actual = "날짜"
                    } else if let clock = responder as? ClockPicker {
                        let segment = try #require(clock.segments.first { $0.part == clock.selected })
                        let y = frame.midY - segment.ink.height / 2 + 1
                        let selected = try sample(root, at: CGPoint(x: frame.minX + segment.ink.midX, y: y))
                        let editing = try sample(root, at: CGPoint(x: frame.minX + 1, y: frame.midY))
                        #expect(selected < editing - 0.025 && editing < 0.98)

                        actual = (clock.accessibilityLabel() ?? "") + (clock.selected.map { String(describing: $0) } ?? "")
                    } else if responder === model.switchField {
                        actual = "종일"
                    } else if let button = responder as? NSButton {
                        actual = button.accessibilityLabel() ?? ""
                    } else { actual = String(describing: type(of: responder)) }
                    print("포커스", passive, backward, expected, actual, frame)
                    try #require(actual == expected)
                    // 강조는 dur 동안 칠해진다. 화면 갱신이 늦게 오는 실행이 있어 기대한 색에 닿을 때까지 조금 더 기다린다.
                    @MainActor func settled(_ colors: [String: CGFloat]) -> Bool {
                        initialColors.allSatisfy { name, initial in
                            guard let color = colors[name] else { return false }
                            return name == expected ? color < initial - 0.015 : abs(color - initial) < 0.01
                        }
                    }
                    var colors = try readBackgrounds()
                    for _ in 0..<4 where !settled(colors) {
                        settle()
                        colors = try readBackgrounds()
                    }
                    for (name, initial) in initialColors {
                        let color = try #require(colors[name])
                        if name == expected { #expect(color < initial - 0.015, "\(name) \(color) / \(initial)") }
                        else { #expect(abs(color - initial) < 0.01, "\(expected) 뒤 \(name) \(color) / \(initial)") }
                    }
                }
                // 첫 역방향 진입과 순환 경계도 실제 창에서 통과한다.
                if passive {
                    try inspect("제목", backward: false)
                    try inspect("알림", backward: true)
                } else { try inspect("알림", backward: true) }
                for field in fields { try inspect(field, backward: false) }
                for field in fields.dropLast().reversed() { try inspect(field, backward: true) }
                if passive {
                    for _ in 0..<3 { try tab(window, backward: true); settle() }
                    let toggle = try #require(model.switchField)
                    #expect(window.firstResponder === toggle)
                    // performClick은 nextEvent로 이벤트 스레드를 깨운다. 그 뒤 시스템 이벤트가 오면 HIToolbox가 메인 런루프에
                    // 멈춤을 보내고, 뒤따르는 비동기 테스트의 바깥 루프가 끝나 테스트 프로세스가 결과 없이 끝난다.
                    #expect(toggle.sendAction(toggle.action, to: toggle.target))
                    settle()
                    #expect(model.dateOnly && !model.showsAlert && model.startField == nil)
                    try tab(window)
                    settle()
                    #expect((window.firstResponder as? NSButton)?.accessibilityLabel() == "캘린더")
                    try tab(window)
                    settle()
                    #expect(window.firstResponder === title.currentEditor())
                }
                model.select(nil)
                settle()
                #expect(window.firstResponder === window)
                coordinator.close()
                try coordinator.show(id, anchor: anchor, selectedID: passive ? nil : item.id)
                settle()
                let reopened = try #require(coordinator.contentView?.window)
                #expect(reopened.firstResponder === reopened)
                coordinator.close()
            }
        }
    }

    private func verifyRings(in view: NSView) {
        #expect(view.focusRingType == .none, "\(type(of: view))")
        for child in view.subviews { verifyRings(in: child) }
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.24)) }

    private func tab(_ window: NSWindow, backward: Bool = false) throws {
        let characters = backward ? "\u{19}" : "\t"
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: backward ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 48))
        NSApp.sendEvent(key)
    }

    private func sample(_ root: NSView, at point: CGPoint) throws -> CGFloat {
        let rect = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        let bitmap = try #require(root.bitmapImageRepForCachingDisplay(in: rect))
        root.cacheDisplay(in: rect, to: bitmap)
        return try #require(bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)).redComponent
    }
}

extension ReminderCandidateTests {
    /// 마우스로 제목을 누른 뒤나 한글 조합을 확정하며 누른 Tab도 제목 다음 칸(날짜)으로 간다.
    @Test func tabLeavesTitleAfterClickOrComposition() throws {
        try fixture { _, store, id in
            let item = ScheduleItem(start: now, title: "야세 신발 보러 성수 방문 출발")
            try store.update(id) { $0.schedules = [item] }
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            let bridge = FakeCalendarBridge()
            coordinator.calendarChoices = bridge.writableChoices(for:)
            let owner = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            defer { coordinator.close(); owner.orderOut(nil) }
            owner.alphaValue = 0
            owner.orderBack(nil)
            let anchor = try #require(owner.contentView)
            for passive in [true, false] {
                for path in ["stale", "composition"] {
                    coordinator.allowsKeyWindows = !passive
                    try coordinator.show(id, anchor: anchor, selectedID: item.id)
                    pause()
                    let root = try #require(coordinator.contentView)
                    let window = try #require(root.window)
                    let model = try #require(coordinator.model)
                    let title = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "제목" })
                    if path == "stale" {
                        // Tab으로 캘린더까지 간 뒤 마우스로 제목을 누른 상태.
                        for _ in 0..<2 { try press(window, backward: true); pause() }
                        #expect((window.firstResponder as? NSButton)?.accessibilityLabel() == "캘린더")
                        window.makeFirstResponder(title)
                        pause()
                        try press(window)
                    } else {
                        window.makeFirstResponder(title)
                        pause()
                        let editor = try #require(title.currentEditor() as? NSTextView)
                        editor.setMarkedText("가", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
                        // 입력기는 조합을 확정한 뒤 Tab을 명령으로 넘긴다.
                        editor.unmarkText()
                        editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
                    }
                    pause()
                    #expect(model.datePicker != nil, "\(passive) \(path) \(String(describing: window.firstResponder))")
                    #expect(window.firstResponder !== title.currentEditor() || title.currentEditor() == nil, "\(passive) \(path)")
                    coordinator.close()
                }
            }
        }
    }

    private func pause() { RunLoop.main.run(until: Date().addingTimeInterval(0.24)) }

    private func press(_ window: NSWindow, backward: Bool = false) throws {
        let characters = backward ? "\u{19}" : "\t"
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: backward ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 48))
        NSApp.sendEvent(key)
    }
}

extension ReminderCandidateTests {
    /// 날짜 고르기가 펼쳐지고 접히는 동안 위쪽 줄은 제자리에 있고 창만 아래로 늘고 준다.
    @Test func datePickerKeepsUpperRowsInPlace() throws {
        try fixture { _, store, id in
            let item = ScheduleItem(start: now, title: "제자리")
            try store.update(id) { $0.schedules = [item] }
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            let owner = NSPanel(contentRect: CGRect(x: 300, y: 700, width: 200, height: 100),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            defer { coordinator.close(); owner.orderOut(nil) }
            owner.alphaValue = 0
            owner.orderFront(nil)
            let anchor = try #require(owner.contentView)
            for passive in [true, false] {
                coordinator.allowsKeyWindows = !passive
                try coordinator.show(id, anchor: anchor, selectedID: item.id)
                pause()
                let root = try #require(coordinator.contentView)
                let window = try #require(root.window)
                let model = try #require(coordinator.model)
                let title = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "제목" })
                func titleTop() -> CGFloat { window.convertToScreen(title.convert(title.bounds, to: nil)).maxY }
                let resting = titleTop()
                for open in [true, false] {
                    if open { model.showDates() } else { model.datePicker = nil }
                    for _ in 0..<6 {
                        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                        #expect(abs(titleTop() - resting) < 0.5, "\(passive) \(open) \(titleTop()) / \(resting)")
                    }
                }
                coordinator.close()
            }
        }
    }
}

extension ReminderCandidateTests {
    /// SwiftUI 포커스 상태와 실제 키 뷰가 어긋나도(키 창에서 AppKit 단추가 포커스를 가진 경우) 알림에서 Tab이 돌고 Shift+Tab이 돌아간다.
    @Test func tabMovesFromAppKitFocusedValueButtons() throws {
        try fixture { _, store, id in
            let item = ScheduleItem(start: now, title: "알림")
            try store.update(id) { $0.schedules = [item] }
            let coordinator = ReminderEditorCoordinator(notes: store, theme: try Theme.bundled())
            let bridge = FakeCalendarBridge()
            coordinator.calendarChoices = bridge.writableChoices(for:)
            let owner = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            defer { coordinator.close(); owner.orderOut(nil) }
            owner.alphaValue = 0
            owner.orderBack(nil)
            for passive in [true, false] {
                coordinator.allowsKeyWindows = !passive
                try coordinator.show(id, anchor: try #require(owner.contentView), selectedID: item.id)
                pause()
                let root = try #require(coordinator.contentView)
                let window = try #require(root.window)
                @MainActor func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
                @MainActor func button(_ label: String) throws -> NSButton {
                    try #require(views(root).compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == label })
                }
                let title = try #require(FieldGeometry.fields(in: root).first { $0.accessibilityLabel() == "제목" })
                // Tab: 알림에서 제목으로 돈다.
                window.makeFirstResponder(try button("알림"))
                pause()
                try press(window)
                pause()
                #expect(window.firstResponder === title.currentEditor(), "\(passive) tab \(String(describing: window.firstResponder))")
                // Shift+Tab: 알림에서 캘린더로, 캘린더에서 종일로.
                window.makeFirstResponder(try button("알림"))
                pause()
                try press(window, backward: true)
                pause()
                #expect(window.firstResponder === (try button("캘린더")), "\(passive) shift-tab")
                try press(window, backward: true)
                pause()
                #expect(window.firstResponder === coordinator.model?.switchField, "\(passive) shift-tab 2")
                coordinator.close()
            }
        }
    }
}
