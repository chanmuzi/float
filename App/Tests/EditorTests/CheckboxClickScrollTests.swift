import AppKit
import Testing
@testable import Editor

/// 체크박스를 마우스로 누르면 보던 자리가 그대로 있어야 한다. 커서가 다른 곳(화면 밖, 가장자리)에 있어도
/// 커서 쪽으로 스크롤하지 않는다.
@MainActor
@Suite struct CheckboxClickScrollTests {
    enum CaretSpot: CaseIterable { case top, bottom, nearViewportEdge }

    @Test(arguments: CaretSpot.allCases)
    func clickingACheckboxKeepsTheViewport(caret spot: CaretSpot) throws {
        let rows = (1...30).map { "앞 줄 \($0)" } + ["- [ ] 할 일"] + (1...30).map { "뒤 줄 \($0)" }
        let h = try EditorHarness(rows.joined(separator: "\n"))
        defer { h.window.close() }
        let scroll = h.controller.scrollView
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 240))
        h.window.contentView = root
        h.window.setContentSize(root.frame.size)
        root.addSubview(scroll)
        scroll.frame = root.bounds
        root.layoutSubtreeIfNeeded()
        h.view.sizeToFit()
        h.editor.focus()
        let todo = 30
        let point = try #require(h.controller.gutterPoint(forLine: todo))
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, point.y - clip.bounds.height / 2)))
        scroll.reflectScrolledClipView(clip)
        let viewport = scroll.documentVisibleRect
        try #require(viewport.minY > 0 && viewport.contains(point))
        switch spot {
        case .top: h.caret(atEndOfLine: 0)
        case .bottom: h.caret(atEndOfLine: rows.count - 1)
        case .nearViewportEdge:
            // 보이는 맨 아래 줄. 커서 둘레 여유 안이라 예전에는 조금씩 밀렸다.
            let bottomLine = try #require((todo..<rows.count).last { row in
                h.controller.gutterPoint(forLine: row).map { viewport.contains($0) } ?? false
            })
            h.caret(atEndOfLine: bottomLine)
        }
        try #require(scroll.documentVisibleRect == viewport)
        let selection = h.view.selectedRange()
        #expect(h.controller.handleMouseDown(at: point))
        #expect(h.editor.text.contains("- [x] 할 일"))
        #expect(h.view.selectedRange() == selection)
        #expect(scroll.documentVisibleRect == viewport)
    }
}
