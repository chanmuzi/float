import AppKit
import SwiftUI
import Theme

/// 시각 안의 숫자 이동, 구분 기호, 오전/오후 순서는 로캘을 아는 AppKit 셀에 맡긴다.
struct ScheduleTimeField: View {
    let model: ReminderEditorModel
    let isEnd: Bool
    let theme: Theme
    let leave: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var highlights = ClockHighlights()

    var body: some View {
        NativeTimePicker(model: model, isEnd: isEnd, theme: theme, leave: leave) { highlights = $0 }
            .background(alignment: .leading) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: theme.component(.settingsNavHoverRadius))
                        .fill(highlights.selected != nil ? theme.color(.surface3) : highlights.inside ? theme.color(.hover) : .clear)
                    ForEach(highlights.segments, id: \.part) { segment in
                        RoundedRectangle(cornerRadius: theme.shape(.checkRadius))
                            .fill(segment.part == highlights.selected ? theme.color(.selected) :
                                  segment.part == highlights.hovered ? theme.color(.hover) : .clear)
                            .frame(width: segment.ink.width, height: segment.ink.height)
                            .offset(x: segment.ink.minX)
                    }
                }.allowsHitTesting(false)
                    .animation(reduced ? nil : theme.motion.animation, value: highlights)
            }
    }
}

private struct ClockHighlights: Equatable {
    var segments: [ScheduleClockSegment] = []
    var inside = false
    var hovered: ScheduleClockPart?
    var selected: ScheduleClockPart?
}

private struct NativeTimePicker: NSViewRepresentable {
    let model: ReminderEditorModel
    let isEnd: Bool
    let theme: Theme
    let leave: (Bool) -> Void
    let highlight: (ClockHighlights) -> Void

    func makeNSView(context: Context) -> ClockPicker {
        let picker = ClockPicker()
        picker.theme = theme
        picker.datePickerStyle = .textField
        picker.datePickerElements = .hourMinute
        picker.isBezeled = false
        picker.isBordered = false
        picker.drawsBackground = false
        picker.focusRingType = .none
        picker.calendar = model.calendar
        picker.timeZone = model.calendar.timeZone
        picker.locale = ScheduleDateSelection.displayLocale
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.change(_:))
        picker.setAccessibilityLabel(isEnd ? "끝" : "시작")
        picker.model = model
        picker.isEnd = isEnd
        return picker
    }

    func updateNSView(_ picker: ClockPicker, context: Context) {
        context.coordinator.parent = self
        picker.font = theme.nsFont(.body, size: theme.tokens.textStyle(.ui).size)
        picker.theme = theme
        picker.textColor = theme.nsColor(.text)
        let value = isEnd ? model.end : model.start
        if picker.dateValue != value {
            picker.dateValue = value
            picker.refreshAfterDateChange()
        }
        picker.neighbor = { [weak model] backward in
            guard let model, model.hasEnd, backward == isEnd else { return nil }
            return backward ? model.startField : model.endField
        }
        picker.exit.leave = leave
        picker.onHighlight = highlight
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ClockPicker, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject {
        var parent: NativeTimePicker
        init(_ parent: NativeTimePicker) { self.parent = parent }
        @objc func change(_ picker: NSDatePicker) {
            parent.model.changeTime(picker.dateValue, isEnd: parent.isEnd)
            picker.invalidateIntrinsicContentSize()
        }
    }
}

/// AppKit이 마지막 세그먼트에서 다음 키 뷰를 찾을 때만 상세 화면의 순서로 돌아간다.
final class ClockPicker: NSDatePicker {
    fileprivate weak var model: ReminderEditorModel?
    fileprivate var isEnd = false
    var neighbor: ((Bool) -> ClockPicker?)?
    let exit = FocusExit()
    fileprivate var theme: Theme?
    fileprivate var onHighlight: ((ClockHighlights) -> Void)?
    private var hoveredX: CGFloat?
    private(set) var selected: ScheduleClockPart?
    private var lastNativePart: ScheduleClockPart?
    private var cachedLayout: (date: Date, font: NSFont?, layout: ScheduleClockLayout)?
    private var clockLayout: ScheduleClockLayout? {
        if let cachedLayout, cachedLayout.date == dateValue, cachedLayout.font == font { return cachedLayout.layout }
        guard let theme, let layout = ScheduleClockLayout(picker: self, theme: theme) else { return nil }
        cachedLayout = (dateValue, font, layout)
        return layout
    }
    var segments: [ScheduleClockSegment] { clockLayout?.segments ?? [] }

    override var intrinsicContentSize: NSSize {
        guard let theme, let layout = clockLayout else { return super.intrinsicContentSize }
        return NSSize(width: ceil(layout.width), height: theme.component(.controlHeight))
    }

    override var firstBaselineOffsetFromTop: CGFloat {
        guard let font, let theme else { return super.firstBaselineOffsetFromTop }
        return (theme.component(.controlHeight) + font.capHeight) / 2
    }

    fileprivate func refreshAfterDateChange() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
        guard selected != nil || hoveredX != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.refreshHighlights() }
    }

    private func refreshHighlights() {
        let segments = segments
        let hovered = hoveredX.flatMap { x in segments.first { $0.ink.minX <= x && x < $0.ink.maxX }?.part }
        onHighlight?(ClockHighlights(segments: segments, inside: hoveredX != nil, hovered: hovered, selected: selected))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout = clockLayout, let context = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        if isFlipped {
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
        }
        textColor.setFill()
        layout.draw(in: context, baseline: bounds.height - firstBaselineOffsetFromTop)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        hoveredX = convert(event.locationInWindow, from: nil).x
        refreshHighlights()
    }
    override func mouseExited(with event: NSEvent) {
        hoveredX = nil
        refreshHighlights()
    }

    override func mouseDown(with event: NSEvent) {
        pressSegment(at: convert(event.locationInWindow, from: nil).x)
    }

    @discardableResult
    func pressSegment(at x: CGFloat) -> ScheduleClockPart? {
        func distance(to segment: ScheduleClockSegment) -> CGFloat {
            max(segment.ink.minX - x, x - segment.ink.maxX, 0)
        }
        guard let window, let hit = segments.min(by: { distance(to: $0) < distance(to: $1) })?.part else { return nil }
        if window.firstResponder !== self { window.makeFirstResponder(self) }
        guard window.firstResponder === self else { return nil }
        selectNativePart(hit)
        if hit == .period, let calendar {
            let previous = dateValue
            let hour = calendar.component(.hour, from: previous)
            if let time = calendar.date(bySettingHour: (hour + 12) % 24, minute: calendar.component(.minute, from: previous),
                                        second: 0, of: previous) {
                dateValue = time
                sendAction(action, to: target)
            }
        }
        refreshHighlights()
        return hit
    }

    /// AppKit은 포커스를 잃어도 마지막 칸을 기억한다. 화살표는 원본 셀 안에서만 이동한다.
    private func selectNativePart(_ part: ScheduleClockPart) {
        let parts = segments.map(\.part)
        guard let window, let current = selected ?? lastNativePart ?? parts.first, let from = parts.firstIndex(of: current),
              let to = parts.firstIndex(of: part) else { return }
        if from != to {
            let left = to < from
            let arrow = left ? "\u{f702}" : "\u{f703}"
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: left ? 123 : 124) else { return }
            for _ in 0..<abs(to - from) { super.keyDown(with: event) }
        }
        selected = part
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            if let entry = window?.keyViewSelectionDirection == .selectingPrevious ? segments.last?.part : segments.first?.part {
                selectNativePart(entry)
            }
            refreshHighlights()
        }
        return accepted
    }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            lastNativePart = selected
            selected = nil
            refreshHighlights()
        }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        let parts = segments.map(\.part)
        let index = selected.flatMap { parts.firstIndex(of: $0) }
        let backward = event.modifierFlags.contains(.shift)
        if event.keyCode == 48, event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let index, index == (backward ? parts.startIndex : parts.count - 1) {
            if let other = neighbor?(backward), let window {
                if backward { window.selectKeyView(preceding: other.exit) }
                else { window.selectKeyView(following: other.exit) }
            } else {
                exit.leave?(backward)
            }
            return
        }
        super.keyDown(with: event)
        guard window?.firstResponder === self else { return }
        if let index, [48, 123, 124].contains(event.keyCode) {
            let back = event.keyCode == 123 || (event.keyCode == 48 && event.modifierFlags.contains(.shift))
            selected = parts[(index + (back ? -1 : 1) + parts.count) % parts.count]
        }
        refreshHighlights()
    }

    #if DEBUG
    func previewHourHover() {
        hoveredX = segments.first { $0.part == .hour }?.ink.midX
        refreshHighlights()
    }
    #endif

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            if isEnd { model?.endField = self } else { model?.startField = self }
        } else if isEnd, model?.endField === self {
            model?.endField = nil
        } else if model?.startField === self {
            model?.startField = nil
        }
        if exit.superview == nil {
            addSubview(exit)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited], owner: self))
        }
    }
    override var nextValidKeyView: NSView? { neighbor?(false) ?? exit }
    override var previousValidKeyView: NSView? { neighbor?(true) ?? exit }

    final class FocusExit: NSView {
        var leave: ((Bool) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override var nextValidKeyView: NSView? { superview }
        override var previousValidKeyView: NSView? { superview }
        override func becomeFirstResponder() -> Bool {
            let backward = window?.keyViewSelectionDirection == .selectingPrevious
            DispatchQueue.main.async { [weak self] in self?.leave?(backward) }
            return true
        }
    }
}
