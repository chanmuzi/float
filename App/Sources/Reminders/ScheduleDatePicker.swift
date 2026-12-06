import DateTime
import AppKit
import SwiftUI
import Theme

struct ScheduleDatePicker: View {
    @Bindable var state: ScheduleDateSelection
    let select: (Date) -> Void
    let apply: (DateTimeExpression) -> Void
    let cancel: () -> Void
    let tab: ((Bool) -> Void)?
    let theme: Theme
    var inline = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var requestedInputFocus = false
    @State private var hoveredDay: Date?
    @FocusState private var inputFocused: Bool
    @FocusState private var gridFocused: Bool
    private let quick = [("오늘", "sun.max"), ("내일", "arrow.right"), ("다음 주", "calendar")]

    var body: some View {
        if inline {
            VStack(spacing: 0) {
                rule
                content
                    .padding(.top, theme.component(.iconButtonGap))
                    .padding(.horizontal, theme.space(.sp1))
                    .padding(.bottom, theme.space(.sp1))
            }.padding(.top, theme.component(.iconButtonGap))
        } else {
            content.padding(theme.component(.chromePaddingEnd))
                .frame(width: theme.component(.datePickerWidth))
                .background(theme.color(.surface), in: RoundedRectangle(cornerRadius: theme.component(.pickerRadius)))
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !state.choosingMonth {
                CommandTextField(text: $state.input, theme: theme, placeholder: "날짜를 입력하세요",
                                 font: inline ? theme.nsFont(.body, size: theme.tokens.textStyle(.ui).size) : nil,
                                 submit: confirm, cancel: cancel, move: { delta in
                    if let index = state.quickIndex {
                        state.quickIndex = min(2, max(0, index + delta))
                        state.input = ""
                    } else { state.moveDay(delta * 7) }
                }, moveDay: state.moveDay, tab: tab)
                .focused($inputFocused)
                .onAppear {
                    if inline && !requestedInputFocus {
                        requestedInputFocus = true
                        inputFocused = true
                    }
                }
                .padding(.horizontal, theme.space(.sp2)).frame(height: theme.component(.rowHeight))
                rule.padding(.bottom, theme.component(.iconButtonGap))
                ForEach(quick.indices, id: \.self) { index in
                    Button { select(state.quickDay(index)) } label: {
                        HStack(spacing: theme.space(.sp2)) {
                            glyph(quick[index].1)
                            Text(quick[index].0)
                            Spacer()
                            Text(state.format(state.quickDay(index), index == 2 ? "M월 d일 E" : "E"))
                                .foregroundStyle(theme.color(.text3))
                        }.padding(.horizontal, theme.space(.sp2)).frame(height: theme.component(.dateCell))
                    }.buttonStyle(SettingsButton(theme: theme, selected: state.quickIndex == index))
                }
                rule.padding(.vertical, theme.space(.sp1)).padding(.horizontal, theme.space(.sp2))
            }
            HStack(spacing: theme.component(.iconButtonGap)) {
                Button(state.format(state.month, state.choosingMonth ? "yyyy년" : "yyyy년 M월")) {
                    state.monthCursor = nil
                    state.choosingMonth.toggle()
                    gridFocused = true
                }.buttonStyle(.plain).font(theme.font(.title))
                Spacer()
                arrow("chevron.left", label: "이전", direction: -1)
                arrow("chevron.right", label: "다음", direction: 1)
            }.frame(height: theme.component(.rowHeight)).padding(.leading, theme.space(.sp2))
                .padding(.trailing, theme.component(.iconButtonGap))
            Group {
                if state.choosingMonth { months } else { days }
            }.focusable().focused($gridFocused).focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return]) { press in
                    if press.key == .return {
                        if state.choosingMonth { state.showMonth(state.month) }
                        else { select(state.cursor) }
                        return .handled
                    }
                    let offset: Int
                    switch press.key {
                    case .leftArrow: offset = -1
                    case .rightArrow: offset = 1
                    case .upArrow: offset = -7
                    default: offset = 7
                    }
                    if state.choosingMonth {
                        let jump = abs(offset) == 7 ? offset.signum() * 4 : offset
                        state.moveMonthCursor(jump)
                    } else { state.moveDay(offset) }
                    return .handled
                }
        }.font(theme.font(.body, size: theme.tokens.textStyle(.ui).size))
            .foregroundStyle(theme.color(.text)).fixedSize(horizontal: false, vertical: true)
            .focusEffectDisabled().onExitCommand(perform: cancel)
    }

    private func confirm() {
        if !state.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let parsed = state.parse() { apply(parsed) }
        } else if let quick = state.quickIndex { select(state.quickDay(quick)) }
        else { select(state.cursor) }
    }

    private var rule: some View { theme.color(.line).frame(height: theme.shape(.borderWidth)) }
    @ViewBuilder private func glyph(_ name: String) -> some View {
        if name == "calendar" {
            // 확정 시안의 16 x 16 뷰박스 경로. 외곽과 머리 구분선만 그린다.
            Canvas { context, size in
                context.scaleBy(x: size.width / 16, y: size.height / 16)
                var path = Path(roundedRect: CGRect(x: 2.5, y: 3, width: 11, height: 10.5), cornerRadius: 2)
                path.move(to: CGPoint(x: 2.5, y: 6.5))
                path.addLine(to: CGPoint(x: 13.5, y: 6.5))
                context.stroke(path, with: .color(theme.color(.text2)),
                               style: StrokeStyle(lineWidth: theme.component(.iconStroke), lineCap: .round, lineJoin: .round))
            }.frame(width: theme.component(.iconSmall), height: theme.component(.iconSmall))
                .accessibilityHidden(true)
        } else {
            Image(systemName: name).font(.system(size: theme.component(.iconMedium))).foregroundStyle(theme.color(.text2))
        }
    }
    private func arrow(_ name: String, label: String, direction: Int) -> some View {
        Button { state.moveHeader(direction); gridFocused = true } label: {
            Image(systemName: name).font(theme.font(.librarySection)).foregroundStyle(theme.color(.text2)).frame(width: theme.component(.controlHeight), height: theme.component(.controlHeight))
        }.buttonStyle(SettingsButton(theme: theme, selected: false)).accessibilityLabel(label)
    }
    private var days: some View {
        VStack(spacing: inline ? 0 : theme.shape(.borderWidth)) {
            HStack(spacing: 0) {
                ForEach(["일","월","화","수","목","금","토"], id: \.self) { day in
                    Text(day).font(theme.font(.librarySection)).foregroundStyle(theme.color(.text3))
                        .frame(maxWidth: .infinity)
                }
            }.frame(height: theme.component(.badgeHeight))
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let date = state.day(row * 7 + col, from: state.week)
                        let today = state.calendar.isDate(date, inSameDayAs: state.now)
                        let selected = state.calendar.isDate(date, inSameDayAs: state.cursor)
                        Button { select(date) } label: {
                            Text(String(state.calendar.component(.day, from: date)))
                                .font(theme.font(.rowSub)).monospacedDigit()
                                .foregroundStyle(theme.color(today ? .warn : date < state.calendar.startOfDay(for: state.now) ? .text3 : .text))
                                .frame(width: theme.component(.dateIndicator), height: theme.component(.dateIndicator))
                                .background(selected ? theme.color(.selected) : dayHovered(date) ? theme.color(.hover) : .clear, in: Circle())
                                .frame(width: theme.component(.dateCell), height: theme.component(.dateCell))
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    if inside { hoveredDay = date } else if hoveredDay == date { hoveredDay = nil }
                                }
                                .animation(reduced ? nil : theme.motion.animation, value: dayHovered(date))
                        }.buttonStyle(.plain).focusable(false).frame(maxWidth: .infinity)
                            .accessibilityLabel(state.format(date, "yyyy년 M월 d일 E"))
                    }
                }
            }
        }.padding(.horizontal, inline ? 0 : theme.space(.sp1)).padding(.bottom, inline ? 0 : theme.space(.sp1))
            .background(WeekScroll(step: theme.component(.dateCell), move: state.scrollWeeks))
    }
    private func dayHovered(_ date: Date) -> Bool {
        guard inline else { return false }
        #if DEBUG
        if let preview = state.previewHoverDay { return state.calendar.isDate(date, inSameDayAs: preview) }
        #endif
        return hoveredDay == date
    }

    private var months: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: theme.component(.chromePaddingEnd)) {
            ForEach(1...12, id: \.self) { index in
                let year = state.calendar.component(.year, from: state.month)
                let date = state.calendar.date(from: DateComponents(year: year, month: index, day: 1))!
                Button { state.showMonth(date); gridFocused = true } label: {
                    Text("\(index)월").foregroundStyle(theme.color(state.calendar.isDate(date, equalTo: state.now, toGranularity: .month) ? .warn : .text))
                        .padding(.horizontal, theme.space(.sp2)).frame(height: theme.component(.segmentHeight))
                        .background(state.calendar.isDate(date, equalTo: state.monthCursor ?? state.cursor, toGranularity: .month) ? theme.color(.selected) : .clear, in: Capsule())
                }.buttonStyle(.plain)
            }
        }.padding(.vertical, theme.component(.chromePaddingEnd))
    }
}

private struct WeekScroll: NSViewRepresentable {
    let step: CGFloat
    let move: (Int) -> Void
    func makeNSView(context: Context) -> WheelView { WheelView() }
    func updateNSView(_ view: WheelView, context: Context) { view.step = step; view.move = move }
    static func dismantleNSView(_ view: WheelView, coordinator: ()) { view.stop() }

    final class WheelView: NSView {
        var step: CGFloat = 1
        var move: ((Int) -> Void)?
        var remainder: CGFloat = 0
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return event }
                if event.phase == .began { remainder = 0 }
                remainder -= event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * step
                let weeks = Int(remainder / step)
                if weeks != 0 { move?(weeks); remainder -= CGFloat(weeks) * step }
                return nil
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
        isolated deinit { stop() }
    }
}

extension ScheduleDatePicker {
    init(state: ScheduleDateSelection, model: ReminderEditorModel, theme: Theme) {
        self.init(state: state, select: model.changeDay, apply: model.applyExpression,
                  cancel: { model.datePicker = nil }, tab: model.tabFromDate, theme: theme, inline: true)
    }
}

/// 일정 편집의 날짜 선택기를 하루 선택에도 사용한다.
package struct ContextDatePicker: View {
    @State private var state: ScheduleDateSelection
    let theme: Theme
    let select: (Date) -> Void
    let cancel: () -> Void

    package init(theme: Theme, select: @escaping (Date) -> Void, cancel: @escaping () -> Void) {
        let now = Date()
        _state = State(initialValue: ScheduleDateSelection(selected: now, now: now, calendar: .current))
        self.theme = theme
        self.select = select
        self.cancel = cancel
    }

    package var body: some View {
        ScheduleDatePicker(state: state, select: select, apply: { select($0.start) }, cancel: cancel, tab: nil, theme: theme)
    }
}
