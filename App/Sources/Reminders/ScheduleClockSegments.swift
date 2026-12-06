import AppKit
import CoreText
import Theme

enum ScheduleClockPart: Hashable { case period, hour, minute }

struct ScheduleClockSegment: Equatable {
    let part: ScheduleClockPart
    let ink: CGRect
}

/// 표시와 칸 바탕이 같은 글리프 윤곽을 사용한다. 날짜 값과 입력은 NSDatePicker가 소유한다.
struct ScheduleClockLayout {
    let width: CGFloat
    let segments: [ScheduleClockSegment]
    private let lines: [(x: CGFloat, line: CTLine)]

    @MainActor
    init?(picker: NSDatePicker, theme: Theme) {
        guard let font = picker.font, let locale = picker.locale, let zone = picker.timeZone else { return nil }
        var style = Date.FormatStyle.dateTime.locale(locale).hour().minute()
        style.timeZone = zone
        if let calendar = picker.calendar { style.calendar = calendar }
        let value = picker.dateValue.formatted(style.attributedStyle)
        let padding = theme.space(.sp1)
        let inset = theme.shape(.borderWidth)
        let glyphGap = inset + theme.component(.scheduleClockInset) + inset
        let height = ceil(font.ascender - font.descender)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        var lines: [(CGFloat, CTLine)] = []
        var segments: [ScheduleClockSegment] = []
        var advance = padding
        var lastInkEdge = padding
        var afterSpace = false
        for run in value.runs {
            let text = String(value.characters[run.range])
            if text.allSatisfy(\.isWhitespace) { afterSpace = true; continue }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            guard !glyphs.isNull else { continue }
            let x: CGFloat
            if lines.isEmpty { x = padding - glyphs.minX }
            else if afterSpace { x = lastInkEdge + glyphGap - glyphs.minX }
            else { x = advance }
            lines.append((x, line))
            advance = x + CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            lastInkEdge = x + glyphs.maxX
            afterSpace = false

            let part: ScheduleClockPart
            switch run.dateField {
            case .amPM: part = .period
            case .hour: part = .hour
            case .minute: part = .minute
            default: continue
            }
            let ink = CGRect(x: x + glyphs.minX - inset, y: 0, width: glyphs.width + 2 * inset, height: height)
            segments.append(ScheduleClockSegment(part: part, ink: ink))
        }
        guard !segments.isEmpty else { return nil }
        self.lines = lines
        self.segments = segments
        width = lastInkEdge + padding
    }

    func draw(in context: CGContext, baseline: CGFloat) {
        context.textMatrix = .identity
        for (x, line) in lines {
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
        }
    }
}
