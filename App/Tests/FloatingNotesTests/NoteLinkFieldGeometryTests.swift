import AppKit
@testable import Editor
import Models
@testable import NotePanel
import Routing
import Store
import Testing
import Theme
@testable import FloatingNotes

@Suite struct NoteLinkFieldGeometryTests {
    @Test(arguments: [NoteDisplayOptions.FormatBar.always, .editing], [true, false])
    func formatButtonKeepsWholeAddressFieldVisible(bar: NoteDisplayOptions.FormatBar, lastLine: Bool) async throws {
        let fixture = try AppFixture()
        defer { fixture.cleanUp() }
        var options = NotePanelDisplayOptions()
        options.formatBar = bar
        // 실제 창과 버튼을 연결하되 사용자 화면에는 띄우지 않는다.
        let environment = NotePanelEnvironment(
            style: PanelStyle(theme: fixture.theme), notes: fixture.notes, spaces: try SpaceStore(location: fixture.location),
            router: RouteDispatcher { _ in }, recorder: WindowStateRecorder(store: fixture.windowStates, log: { _ in }),
            makeBodyEditor: fixture.editors.makeEditor, options: { options }, now: Date.init, log: { _ in }
        )
        let address = "https://example.com/thread"
        var rows = (1...30).map { "앞 줄 \($0)" }
        rows += ["- 상위 항목", "\t- [uber KG 슬랙 스레드](\(address))"]
        if !lastLine { rows += (1...12).map { "뒤 줄 \($0)" } }
        let body = rows.joined(separator: "\n")
        let note = try fixture.notes.create(NoteDraft(body: body))
        let host = NoteWindowController(note: note, frame: CGRect(x: 0, y: 0, width: 340, height: 200),
                                        state: NoteWindowState(), environment: environment)
        let window = host.panel
        window.allowsKey = false
        let editor = try #require(fixture.editors.editor(for: note.id)?.editor)
        editor.controller.forcesActiveAppearance = true
        editor.focus()
        host.root.layoutSubtreeIfNeeded()
        let windowFrame = window.frame
        let view = editor.controller.textView
        let scroll = host.root.scrollView
        let selection = (body as NSString).range(of: "슬랙 스레드")
        view.setSelectedRange(selection)
        let anchor = try #require(editor.controller.segmentRects(for: selection).last)
        let clip = scroll.contentView
        clip.scroll(to: CGPoint(x: 0, y: ceil(anchor.maxY) - clip.bounds.height))
        scroll.reflectScrolledClipView(clip)
        try #require(host.root.cornerButtons.showsFormats && scroll.documentVisibleRect.contains(anchor))
        try #require(scroll.documentVisibleRect.minY > 0 && scroll.documentVisibleRect.maxY < anchor.maxY + fixture.theme.component(.editorLinkFieldGap))
        let button = try #require(host.root.cornerButtons.subviews.first { $0.accessibilityLabel() == "링크" })
        let point = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let viewport = scroll.documentVisibleRect
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            window.sendEvent(event)
        }
        // 포커스 변경에 예약된 스크롤과 막대 배치가 반영된 뒤의 좌표를 잰다.
        try await Task.sleep(for: .milliseconds(100))
        host.root.layoutSubtreeIfNeeded()
        let field = editor.controller.linkField
        try #require(!field.isHidden && field.address == address)
        #expect(window.frame == windowFrame)
        let panel = try #require(editor.controller.linkPanel)
        #expect(panel.parent === window && field.window === panel)
        #expect(scroll.documentVisibleRect == viewport)
        let anchorOnScreen = window.convertToScreen(view.convert(anchor, to: nil))
        #expect(panel.frame.maxY <= anchorOnScreen.minY || panel.frame.minY >= anchorOnScreen.maxY)
        #expect(panel.frame.intersection(window.frame).height < panel.frame.height || panel.frame.minY >= anchorOnScreen.maxY)
    }
}
