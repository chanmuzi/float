import AppKit
import Theme

// 링크의 주소는 화면에 보이지 않는다(`[글자](주소)`에서 글자만 보인다). 주소를 적고 고치는 일은
// 고른 글자 아래에 뜨는 작은 칸에서 한다.

extension EditorController {
    var currentLinkTarget: LinkTarget? {
        EditorCommands.linkTarget(document, selection: clamped(textView.selectedRange()))
    }

    var linkSelectionHelp: String {
        let selection = textView.selectedRange()
        if selection.length == 0 { return "링크로 만들 본문 글자를 먼저 선택하세요." }
        if NSMaxRange(selection) > NSMaxRange(document.line(at: selection.location).fullRange) {
            return "한 줄 안에서 링크로 만들 글자를 선택하세요."
        }
        return "코드나 기존 링크의 경계를 걸치지 않게 글자를 선택하세요."
    }

    func explainRejectedLink(_ reason: String) {
        onRejectedEdit()
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: reason, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func beginLinkEditing() {
        guard !textView.hasMarkedText(), textView.isEditable else { return }
        guard let target = currentLinkTarget else { explainRejectedLink(linkSelectionHelp); return }
        beginLinkEditing(target)
    }

    private func beginLinkEditing(_ target: LinkTarget) {
        guard linkSession == nil, !textView.hasMarkedText(), textView.isEditable,
              let anchor = linkAnchor(target), let window = textView.window else { return }
        dismissLinkPanel()
        linkSession = (target, documentVersion)
        linkField.input.toolTip = nil
        linkField.input.setAccessibilityHelp(nil)
        linkField.address = EditorCommands.linkAddress(document, for: target)
        let title: String?
        switch target {
        case .existing(let span): title = EditorCommands.linkTitle(document, span: span)
        case .new: title = nil
        }
        linkField.configure(title: title)
        linkField.isHidden = false
        let panel = presentLinkPanel(view: linkField, editing: true, host: window, anchor: anchor)
        panel.initialFirstResponder = linkField.input
        panel.makeFirstResponder(linkField.input)
        linkField.selectAddress()
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: title == nil ? "링크 추가" : "링크 고치기", .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }

    private func linkAnchor(_ target: LinkTarget) -> CGRect? {
        let range: NSRange
        switch target {
        case .existing(let span): range = span.contentRange
        case .new(let selected): range = selected
        }
        guard let rect = segmentRects(for: clamped(range)).last else { return nil }
        return textView.window?.convertToScreen(textView.convert(rect, to: nil))
    }

    @discardableResult
    private func presentLinkPanel(view: NSView, editing: Bool, host: NSWindow, anchor: CGRect) -> LinkPanel {
        let panel = LinkPanel(view: view, editing: editing, host: host, anchor: anchor,
                              clip: textView.enclosingScrollView?.contentView, theme: theme)
        panel.onDismiss = { [weak self] in self?.dismissLinkPanel() }
        linkPanel = panel
        return panel
    }

    func updateLinkHover() {
        guard linkSession == nil else { return }
        linkHoverTask?.cancel()
        guard let hit = hoveredLink, document.lines.indices.contains(hit.line) else {
            scheduleLinkInfoDismissal()
            return
        }
        let line = document.lines[hit.line]
        guard let span = line.markedSpans.first(where: { span in
            if case .link = span.kind { return span.range.location == line.start + hit.offset }
            return false
        }), let window = textView.window else { dismissLinkPanel(); return }
        if linkInfoSpan == span, let panel = linkPanel {
            panel.animator().alphaValue = 1
            return
        }
        dismissLinkPanel()
        let viewport = textView.visibleRect
        let origin = window.frame.origin
        let delay = theme.motion.duration
        linkHoverTask = Task { [weak self, weak window] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let window, window.frame.origin == origin,
                  textView.window === window, textView.visibleRect == viewport,
                  let anchor = linkAnchor(.existing(span)) else { return }
            let address = EditorCommands.linkAddress(document, for: .existing(span))
            let bar = LinkInfoBar(address: address, theme: theme)
            bar.copyButton.onPress = { [weak self, weak bar] in
                guard let bar else { return }
                self?.copyLinkAddress(address)
                NSAccessibility.post(element: bar.copyButton, notification: .announcementRequested, userInfo: [
                    .announcement: "링크 주소를 복사했습니다.", .priority: NSAccessibilityPriorityLevel.medium.rawValue
                ])
            }
            bar.editButton.onPress = { [weak self] in self?.beginLinkEditing(.existing(span)) }
            bar.onHover = { [weak self] inside in
                if inside {
                    self?.linkHoverTask?.cancel()
                    self?.linkPanel?.animator().alphaValue = 1
                } else { self?.scheduleLinkInfoDismissal() }
            }
            linkInfoSpan = span
            let panel = presentLinkPanel(view: bar, editing: false, host: window, anchor: anchor)
            if !Self.reduceMotion {
                panel.alphaValue = 0
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = delay
                    context.timingFunction = theme.motion.timingFunction
                    panel.animator().alphaValue = 1
                }
            }
        }
    }

    private func scheduleLinkInfoDismissal() {
        linkHoverTask?.cancel()
        guard linkPanel != nil, linkSession == nil else { return }
        let delay = theme.motion.duration
        linkHoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, hoveredLink == nil, let panel = linkPanel else { return }
            if panel.isVisible && panel.frame.contains(NSEvent.mouseLocation) { return }
            if !Self.reduceMotion {
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = delay
                    context.timingFunction = theme.motion.timingFunction
                    panel.animator().alphaValue = 0
                }
            }
            if !Task.isCancelled, panel === linkPanel { dismissLinkPanel() }
        }
    }

    /// 주소 칸에서 Return. 그사이에 원문이 바뀌었으면(다른 프로그램이 고침) 넣지 않는다.
    func commitLink(_ address: String) {
        guard let session = linkSession else { return }
        guard session.version == documentVersion else { cancelLinkEditing(); return }
        let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty, LinkPolicy.openableURL(value) == nil {
            let help = "http, https 또는 mailto 주소를 입력하세요."
            linkField.input.toolTip = help
            linkField.input.setAccessibilityHelp(help)
            explainRejectedLink(help)
            return
        }
        if !value.isEmpty, case .existing = session.target, linkField.titleInput.stringValue.isEmpty {
            explainRejectedLink("링크 제목을 입력하세요.")
            linkPanel?.makeFirstResponder(linkField.titleInput)
            return
        }
        guard let edit = EditorCommands.setLink(document, target: session.target, address: value, title: linkField.titleInput.stringValue) else {
            if value.isEmpty { cancelLinkEditing() } else { explainRejectedLink(linkSelectionHelp) }
            return
        }
        cancelLinkEditing()
        apply(edit)
    }

    func cancelLinkEditing() {
        guard linkSession != nil else { return }
        let restoreKey = linkPanel?.isKeyWindow == true
        let host = textView.window
        dismissLinkPanel()
        if restoreKey { host?.makeKey() }
    }

    func dismissLinkPanel() {
        linkHoverTask?.cancel()
        linkHoverTask = nil
        linkSession = nil
        linkInfoSpan = nil
        let panel = linkPanel
        linkPanel = nil
        panel?.dismiss()
        linkField.isHidden = true
    }

    /// 그 범위의 글자가 차지하는 사각형들(화면 줄마다 하나). 텍스트 뷰 좌표.
    func segmentRects(for range: NSRange) -> [CGRect] {
        let base = contentStorage.documentRange.location
        guard let start = contentStorage.location(base, offsetBy: range.location),
              let end = contentStorage.location(base, offsetBy: NSMaxRange(range)),
              let textRange = NSTextRange(location: start, end: end) else { return [] }
        ensureLayout(for: textRange)
        let origin = textView.textContainerOrigin
        var rects: [CGRect] = []
        layoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            rects.append(frame.offsetBy(dx: origin.x, dy: origin.y))
            return true
        }
        return rects
    }
}
