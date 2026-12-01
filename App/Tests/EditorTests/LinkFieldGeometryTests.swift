import AppKit
import CoreText
import FieldTestSupport
import Testing
import Theme
@testable import Editor

@MainActor @Test func linkFieldGeometry() throws {
    let url = try ThemeResources.fontsDirectoryURL().appendingPathComponent("D2Coding.ttf") as CFURL
    let registered = CTFontManagerRegisterFontsForURL(url, .process, nil)
    defer { if registered { CTFontManagerUnregisterFontsForURL(url, .process, nil) } }
    let theme = try Theme.bundled()
    let field = LinkField(theme: theme)
    field.apply(theme: theme, style: EditorStyle(theme: theme, configuration: .init(), increaseContrast: false))
    #expect(field.input.font?.familyName == "D2Coding")
    let bar = LinkInfoBar(address: "https://example.com", theme: theme)
    #expect(bar.subviews.compactMap { $0 as? NSTextField }.first?.font == field.input.font)
    field.configure(title: "제목")
    try FieldGeometry.verifyHosted(field, labels: ["링크 주소", "링크 제목"])
}

@MainActor
@Suite struct LinkFieldGeometryTests {
    enum Entry: CaseIterable { case shortcut, contextMenu }

    @Test(arguments: [false, true])
    func inputRowsKeepPanelAndTextInsets(existing: Bool) throws {
        let address = "https://example.com/team/weekly-notes"
        let h = try EditorHarness.at(existing ? "[링|크](\(address))" : "새 |링크")
        defer { h.window.close() }
        if !existing { h.view.setSelectedRange(NSRange(location: 2, length: 2)) }
        h.perform(.link)
        let panel = try #require(h.controller.linkPanel)
        let field = h.controller.linkField
        panel.contentView?.layoutSubtreeIfNeeded()
        let row = try #require(field.input.superview)
        let inset = h.theme.space(.sp2)
        #expect(row.frame.minX == inset && row.frame.maxX == field.bounds.maxX - inset)
        #expect(row.frame.height == h.theme.component(.controlHeight))
        #expect(row.layer?.cornerRadius == h.theme.shape(.controlRadius))
        #expect(row.layer?.borderWidth == h.theme.shape(.borderWidth))
        #expect(field.input.frame.minX == h.theme.component(.editorLinkFieldPadX))
        #expect(row.bounds.maxX - field.input.frame.maxX == field.input.frame.minX)
        #expect(field.input.placeholderAttributedString?.string == "https://")
        #expect(field.titleInput.placeholderAttributedString?.string == "링크 제목")
        let titleRow = try #require(field.titleInput.superview)
        #expect(titleRow.isHidden == !existing)
        guard existing else { return }
        #expect(titleRow.frame.minY - row.frame.maxY == h.theme.space(.sp1))
        #expect(titleRow.frame.size == row.frame.size && titleRow.frame.minX == row.frame.minX)
        let editor = try #require(field.input.currentEditor() as? NSTextView)
        #expect(editor.selectedRange() == NSRange(location: 0, length: address.utf16.count))
        let firstGlyph = editor.firstRect(forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)
        let addressX = panel.convertFromScreen(firstGlyph).minX
        let cell = try #require(field.titleInput.cell)
        let padding = try #require(editor.textContainer).lineFragmentPadding
        let titleRect = field.titleInput.convert(cell.titleRect(forBounds: field.titleInput.bounds), to: nil)
        #expect(abs(addressX - (titleRect.minX + padding)) <= 1 / panel.backingScaleFactor)
    }

    @Test(arguments: [false, true], Entry.allCases)
    func partialLinkAtBottomOfScrolledViewport(showsFormatBar: Bool, entry: Entry) throws {
        let address = "https://example.com/thread"
        let rows = (1...24).map { "앞 줄 \($0)" }
            + ["- 상위 항목", "\t- [uber KG 슬랙 스레드](\(address))"]
            + (1...12).map { "뒤 줄 \($0)" }
        let body = rows.joined(separator: "\n")
        let h = try EditorHarness(body)
        defer { h.window.close() }
        let scroll = h.controller.scrollView
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 200))
        h.window.contentView = root
        h.window.setContentSize(root.frame.size)
        root.addSubview(scroll)
        // 노트 창은 서식 막대 높이를 본문 스크롤 뷰의 프레임에서 뺀다.
        let chrome = h.theme.shape(.chromeHeight)
        let bottom = showsFormatBar ? chrome : 0
        scroll.frame = NSRect(x: 0, y: bottom, width: root.bounds.width,
                              height: root.bounds.height - chrome - h.theme.shape(.borderWidth) - bottom)
        root.layoutSubtreeIfNeeded()
        h.view.sizeToFit()
        h.editor.focus()
        let selection = (body as NSString).range(of: "슬랙 스레드")
        h.view.setSelectedRange(selection)
        let anchor = try #require(h.controller.segmentRects(for: selection).last)
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: ceil(anchor.maxY) - clip.bounds.height))
        scroll.reflectScrolledClipView(clip)
        try #require(scroll.documentVisibleRect.minY > 0 && scroll.documentVisibleRect.contains(anchor))
        try #require(scroll.documentVisibleRect.maxY < anchor.maxY + h.theme.component(.editorLinkFieldGap))
        let viewport = scroll.documentVisibleRect
        let contentHeight = h.editor.contentHeight
        switch entry {
        case .shortcut:
            try #require(h.key(EditorShortcuts.Key.k, "k", .command))
        case .contextMenu:
            let point = h.view.convert(NSPoint(x: anchor.midX, y: anchor.midY), to: nil)
            let event = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: h.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            let menu = try #require(h.view.menu(for: event))
            let item = try #require(menu.item(withTitle: "링크 고치기"))
            menu.performActionForItem(at: menu.index(of: item))
        }
        root.layoutSubtreeIfNeeded()
        let field = h.controller.linkField
        try #require(!field.isHidden && field.address == address)
        let panel = try #require(h.controller.linkPanel)
        #expect(panel.parent === h.window && field.window === panel)
        #expect(h.editor.contentHeight == contentHeight)
        #expect(scroll.documentVisibleRect == viewport)
        #expect(field.titleInput.stringValue == "uber KG 슬랙 스레드")
        let fullLabel = (body as NSString).range(of: "uber KG 슬랙 스레드")
        let lastSegment = try #require(h.controller.segmentRects(for: fullLabel).last)
        let screenAnchor = h.window.convertToScreen(h.view.convert(lastSegment, to: nil))
        let screen = try #require(h.window.screen ?? NSScreen.main)
        let expectedX = min(max(screen.visibleFrame.minX, screenAnchor.minX), screen.visibleFrame.maxX - panel.frame.width)
        #expect(panel.frame.minX == expectedX.rounded())
        clip.scroll(to: NSPoint(x: 0, y: viewport.minY - anchor.height))
        #expect(h.controller.linkPanel == nil)
    }
}

extension LinkFieldGeometryTests {
    @Test func hoverCopiesAndEditsWithoutChangingBodySelection() async throws {
        let h = try EditorHarness.at("앞| [기록](https://example.com)")
        let oldSelection = h.view.selectedRange()
        let rect = try #require(h.controller.segmentRects(for: (h.editor.text as NSString).range(of: "기록")).last)
        _ = h.controller.handleMouseMoved(at: CGPoint(x: rect.midX, y: rect.midY))
        #expect(h.controller.linkPanel == nil)
        await h.controller.linkHoverTask?.value
        let panel = try #require(h.controller.linkPanel)
        let bar = try #require(panel.contentView?.subviews.first as? LinkInfoBar)
        #expect(!panel.canBecomeKey && h.view.selectedRange() == oldSelection)
        var copied: String?
        h.controller.copyLinkAddress = { copied = $0 }
        #expect(bar.copyButton.accessibilityPerformPress())
        #expect(copied == "https://example.com")
        #expect(bar.editButton.accessibilityPerformPress())
        let field = h.controller.linkField
        #expect(field.titleInput.stringValue == "기록" && field.window !== panel)
        #expect(h.view.selectedRange() == oldSelection)
        field.titleInput.stringValue = "바꾼 [기록]"
        h.step { h.controller.commitLink("https://example.com/new") }
        #expect(h.editor.text == #"앞 [바꾼 \[기록\]](https://example.com/new)"#)
        h.undo()
        #expect(h.editor.text == "앞 [기록](https://example.com)")
    }

    @Test func bareURLDoesNotShowInfo() async throws {
        let h = try EditorHarness("https://example.com")
        let rect = try #require(h.controller.segmentRects(for: NSRange(location: 0, length: 5)).last)
        let point = CGPoint(x: rect.midX, y: rect.midY)
        try #require(h.controller.hit(at: point) != nil)
        _ = h.controller.handleMouseMoved(at: point)
        await h.controller.linkHoverTask?.value
        #expect(h.controller.linkPanel == nil)
    }

    @Test func removePreservesOriginalTextAndFormatting() throws {
        let h = try EditorHarness.at(#"[**기록** \[|초안\]](https://example.com)"#)
        h.perform(.link)
        let field = h.controller.linkField
        #expect(field.titleInput.stringValue == "기록 [초안]")
        field.titleInput.stringValue = "저장하지 않은 제목"
        h.step { #expect(field.removeRow.accessibilityPerformPress()) }
        #expect(h.editor.text == #"**기록** \[초안\]"#)
        #expect(h.controller.linkPanel == nil)
    }

    @Test func insufficientScreenSpaceOpensAboveAcrossDisplayOrigins() {
        let size = CGSize(width: 220, height: 100)
        let screen = CGRect(x: -800, y: -400, width: 800, height: 600)
        let anchor = CGRect(x: -50, y: -380, width: 20, height: 24)
        let panel = LinkPanel.position(size: size, anchor: anchor, screen: screen, gap: 4)
        #expect(screen.contains(panel) && panel.minY == anchor.maxY + 4 && panel.maxX == screen.maxX)
    }
}

extension LinkFieldGeometryTests {
    @Test func tabPreservesDraftAndEscapeDiscardsIt() throws {
        let h = try EditorHarness.at("[원래 |제목](https://example.com)")
        h.perform(.link)
        let panel = try #require(h.controller.linkPanel)
        let field = h.controller.linkField
        let urlEditor = try #require(field.input.currentEditor() as? NSTextView)
        #expect(urlEditor.selectedRange().length == field.address.utf16.count)
        #expect(field.control(field.input, textView: urlEditor, doCommandBy: NSResponder.tab))
        let titleEditor = try #require(field.titleInput.currentEditor() as? NSTextView)
        field.titleInput.stringValue = "수정 중"
        #expect(field.control(field.titleInput, textView: titleEditor, doCommandBy: NSResponder.tab))
        #expect(panel.firstResponder === field.removeRow)
        panel.cancelOperation(nil)
        #expect(h.marked == "[원래 |제목](https://example.com)" && h.controller.linkPanel == nil)
    }

    @Test func movingNoteDismissesPanel() throws {
        let h = try EditorHarness.at("[링|크](https://example.com)")
        h.perform(.link)
        try #require(h.controller.linkPanel != nil)
        h.window.setFrameOrigin(CGPoint(x: 180, y: 240))
        #expect(h.controller.linkPanel == nil)
    }
}
