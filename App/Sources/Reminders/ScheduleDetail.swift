import AppKit
import CoreText
import Models
import SwiftUI
import Theme

struct ScheduleDetail: View {
    @Bindable var model: ReminderEditorModel
    let item: ScheduleItem
    let theme: Theme
    private enum Field: Hashable { case title, day, start, end, allDay, calendar, alert }
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var switchHovered = false
    @State private var switchFocused = false
    @State private var dayHovered = false
    @FocusState private var focus: Field?
    private var destination: ScheduleDestination? { model.destinationForItem(item) }
    private var dateFormat: Date.FormatStyle {
        .dateTime.locale(ScheduleDateSelection.displayLocale).month().day().weekday(.abbreviated)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: theme.component(.iconButtonGap)) {
                iconButton("chevron.left", "목록으로") { model.select(nil) }
                Spacer()
                SegmentGroup(theme: theme) {
                    ForEach([ScheduleItem.Kind.event, .reminder], id: \.self) { kind in
                        Button {
                            guard item.kind != kind else { return }
                            model.hasEnd = kind == .event
                            if model.hasEnd && model.end <= model.start { model.end = model.calendar.date(byAdding: .hour, value: 1, to: model.start)! }
                            model.save()
                        } label: {
                            Text(kind == .event ? "일정" : "리마인더")
                                .font(theme.font(.rowSub, weight: theme.tokens.textStyle(item.kind == kind ? .title : .body).weight))
                                .padding(.horizontal, theme.component(.settingsSegmentPad))
                                .frame(height: theme.component(.segmentItem))
                                .background(item.kind == kind ? theme.color(.surface) : .clear, in: RoundedRectangle(cornerRadius: theme.shape(.controlRadius)))
                        }.buttonStyle(SettingsButton(theme: theme, selected: false)).focusable(false)
                            .accessibilityAddTraits(item.kind == kind ? .isSelected : [])
                    }
                }
                .padding(.trailing, theme.space(.sp1))
                iconButton("trash", "삭제") { model.remove() }
            }.padding(.horizontal, theme.space(.sp1)).frame(height: theme.shape(.chromeHeight))
            HStack(spacing: theme.component(.scheduleInset)) {
                Circle().fill(markerColor).measureScheduleCenter("titleDot").frame(width: theme.component(.menuDot), height: theme.component(.menuDot))
                    .frame(width: theme.component(.iconLarge))
                ScheduleTextLayout(capHeight: theme.nsFont(.scheduleTitle).capHeight) {
                    CommandTextField(text: Binding(get: { model.title }, set: model.changeTitle),
                                     theme: theme, placeholder: "제목", style: .scheduleTitle, focusToken: nil,
                                     submit: { focus = .day; model.showDates() },
                                     cancel: { model.select(nil) },
                                     // 한글 조합 중 누른 Tab은 입력기가 확정한 뒤 명령으로 넘어온다.
                                     tab: { backward in advance(from: .title, backward: backward, in: model.switchField?.window) })
                        .measureScheduleCenter("title", capHeight: theme.nsFont(.scheduleTitle).capHeight)
                        .focused($focus, equals: .title)
                }
            }.padding(.horizontal, theme.component(.scheduleInset)).frame(height: theme.shape(.chromeHeight))
            row("clock") {
                HStack(spacing: theme.component(.iconButtonGap)) {
                    Button {
                        if model.datePicker == nil { model.showDates() } else { model.datePicker = nil }
                    } label: {
                        label(dateLabel).fixedSize().frame(height: theme.component(.controlHeight))
                            .padding(.horizontal, theme.component(.settingsNavHoverOutset))
                            .background(dayHighlighted ? theme.color(.hover) : .clear,
                                        in: RoundedRectangle(cornerRadius: theme.component(.settingsNavHoverRadius)))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focus, equals: .day)
                        .onHover { dayHovered = $0 }
                        .animation(reduced ? nil : theme.motion.animation, value: dayHighlighted)
                        // 부모가 정한 자리는 움직임 밖에 둔다. 날짜 고르기가 열리는 순간 날짜가 날아가 보였다.
                        .geometryGroup()
                        .background(DatePickerRegion(model: model, content: false))
                        .padding(.leading, -theme.component(.settingsNavHoverOutset))
                    if !model.dateOnly {
                        HStack(spacing: 0) {
                            timeField(isEnd: false)
                            if model.hasEnd {
                                label("~").foregroundStyle(theme.color(.text3)).padding(rangeSeparatorInsets)
                                timeField(isEnd: true)
                            }
                        }
                    }
                }
            }
            if let state = model.datePicker {
                ScheduleDatePicker(state: state, model: model, theme: theme)
                    .background(DatePickerRegion(model: model, content: true))
                    .padding(.horizontal, theme.component(.scheduleInset))
                    // 창은 한 번에 커지고 줄어든다. 위 줄의 자리는 움직이지 않고 날짜 고르기만 나타난다.
                    .transition(.opacity.animation(reduced ? nil : theme.motion.animation))
            }
            row("sun.max") {
                label("종일").foregroundStyle(theme.color(.text2))
                Spacer()
                SettingsSwitchTrack(theme: theme, compact: true, isOn: model.dateOnly, highlighted: switchHovered || switchFocused)
                    .overlay(ScheduleSwitchButton(model: model, focused: { switchFocused = $0 }))
                    .onHover { switchHovered = $0 }
                    .measureScheduleCenter("switch")
            }
            row("calendar") {
                let choices = model.calendarChoices(item.kind)
                DestinationPicker(title: "캘린더", choices: choices, current: destination,
                                  selectedID: item.pendingCalendarID ?? destination?.calendarID ?? (choices.filter { $0.destination == destination }.count == 1
                                      ? choices.first { $0.destination == destination }?.id : nil), includesDefault: false, theme: theme) { id in
                    if let id { model.chooseCalendar(id) }
                }.measureScheduleCenter("calendarValue", capHeight: rowFont.capHeight).disabled(choices.isEmpty).focused($focus, equals: .calendar)
            }
            if model.showsAlert {
                row("bell") {
                    label("알림").foregroundStyle(theme.color(.text2))
                    Spacer()
                    ValuePopup.alert(label: "알림", selection: item.alert, defaultLabel: model.defaultAlertLabel,
                                     theme: theme, choose: model.chooseAlert)
                        .measureScheduleCenter("alertValue", capHeight: rowFont.capHeight).focused($focus, equals: .alert)
                }
            }
            if let line = item.inlineSource?.line ?? item.todo?.line, line >= 0 {
                theme.color(.line).frame(height: theme.shape(.borderWidth)).padding(.horizontal, theme.component(.scheduleInset))
                    .padding(.vertical, theme.space(.sp1))
                row("text.alignleft") {
                    label("본문 \(line + 1)번째 줄").foregroundStyle(theme.color(.text3))
                }
            }
        }
            .font(theme.font(.body, size: theme.tokens.textStyle(.ui).size))
            .background(ScheduleTabOrder(model: model) { backward, responder in
                advance(from: responder.flatMap(field(of:)), backward: backward, in: responder?.window)
            })
            .onChange(of: model.tabDestination) { _, backward in
                guard let backward else { return }
                if backward { focus = .title }
                else if model.dateOnly { model.focusSwitch() }
                else { model.focusTime(isEnd: false) }
                model.tabDestination = nil
            }
    }

    /// 21장 Tab 순서로 다음 칸에 포커스를 옮긴다. 현재 칸이 없으면 처음(거꾸로는 끝)부터.
    /// 키 입력을 받는 뷰가 어느 칸인지. SwiftUI의 포커스 상태는 키 창에서 AppKit 단추와 어긋날 수 있어 실제 뷰로 정한다.
    private func field(of responder: NSView) -> Field? {
        if responder is NSTextView { return .title }
        if let toggle = model.switchField, responder === toggle || responder.isDescendant(of: toggle) { return .allDay }
        var view: NSView? = responder
        while let current = view {
            if let button = current as? NSButton {
                switch button.accessibilityLabel() {
                case "캘린더": return .calendar
                case "알림": return .alert
                default: break
                }
            }
            view = current.superview
        }
        return focus == .day ? .day : nil
    }

    /// 접근성 이름으로 창 안의 단추나 칸을 찾는다.
    private func control(_ label: String, in window: NSWindow?) -> NSView? {
        func search(_ view: NSView) -> NSView? {
            if view.accessibilityLabel() == label, view.acceptsFirstResponder { return view }
            for child in view.subviews { if let found = search(child) { return found } }
            return nil
        }
        return window?.contentView.flatMap(search)
    }

    private func advance(from current: Field?, backward: Bool, in window: NSWindow?) {
        let times: [Field] = model.dateOnly ? [] : (model.hasEnd ? [.start, .end] : [.start])
        let fields: [Field] = [.title, .day] + times + [.allDay] + (model.calendarChoices(item.kind).isEmpty ? [] : [.calendar])
            + (model.showsAlert ? [.alert] : [])
        let next: Field
        if let current, let index = fields.firstIndex(of: current) {
            next = fields[(index + (backward ? -1 : 1) + fields.count) % fields.count]
        } else {
            next = backward ? fields[fields.count - 1] : .title
        }
        if next == .start || next == .end {
            model.focusTime(isEnd: next == .end, backward: backward)
        } else if next == .allDay {
            model.focusSwitch()
        } else if next != .day, let view = control(next == .title ? "제목" : next == .calendar ? "캘린더" : "알림", in: window) {
            // AppKit 칸은 바로 옮긴다. SwiftUI 상태가 이미 같은 값이면 focus를 다시 넣어도 움직이지 않는다.
            window?.makeFirstResponder(view)
            focus = next
        } else {
            focus = next
            if next == .day { model.showDates() }
        }
    }

    private var dayHighlighted: Bool { dayHovered || focus == .day || model.datePicker != nil }

    private var markerColor: Color {
        guard let color = destination?.color else { return theme.color(.text2) }
        return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
    }

    private var dateLabel: String {
        model.start.formatted(dateFormat)
            .replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
    }

    private var rowFont: NSFont { theme.nsFont(.body, size: theme.tokens.textStyle(.ui).size) }

    private var rangeSeparatorInsets: EdgeInsets {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "~", attributes: [.font: rowFont]))
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let width = ceil(advance * displayScale) / displayScale
        let leftBearing = ceil(ink.minX * displayScale) / displayScale
        let rightBearing = width - (ink.maxX * displayScale).rounded() / displayScale
        let gap = theme.space(.sp2)
        return EdgeInsets(top: 0, leading: gap - leftBearing, bottom: 0, trailing: gap - rightBearing)
    }

    private func label(_ value: String) -> some View {
        ScheduleTextLayout(capHeight: rowFont.capHeight) {
            Text(verbatim: value).lineLimit(1).measureScheduleCenter(value, capHeight: rowFont.capHeight)
        }
    }

    private func timeField(isEnd: Bool) -> some View {
        ScheduleTimeField(model: model, isEnd: isEnd, theme: theme) { backward in
            if backward { model.showDates() } else { model.focusSwitch() }
        }
    }

    private func row<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: theme.component(.scheduleInset)) {
            ScheduleGlyph(symbol: symbol, theme: theme).foregroundStyle(theme.color(.text3))
                .frame(width: theme.component(.iconLarge)).measureScheduleCenter(symbol)
            content()
        }.padding(.horizontal, theme.component(.scheduleInset)).frame(height: theme.component(.detailRow))
    }
    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ScheduleGlyph(symbol: symbol, theme: theme)
                .frame(width: theme.component(.noteTopButtonSize), height: theme.component(.noteTopButtonSize))
        }.buttonStyle(SettingsButton(theme: theme, selected: false)).focusable(false).accessibilityLabel(label)
    }
}

private struct DatePickerRegion: NSViewRepresentable {
    let model: ReminderEditorModel
    let content: Bool
    func makeNSView(context: Context) -> Host {
        let view = Host()
        view.model = model
        view.content = content
        return view
    }
    func updateNSView(_ view: Host, context: Context) {}
    final class Host: NSView {
        weak var model: ReminderEditorModel?
        var content = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            guard window != nil else { return }
            if content { model?.pickerContent = self } else { model?.pickerAnchor = self }
        }
    }
}
