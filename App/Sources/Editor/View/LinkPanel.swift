import AppKit
import Theme

/// 본문과 독립된 화면 좌표를 쓰는 노트의 자식 창.
final class LinkPanel: NSPanel {
    private let editing: Bool
    private weak var clip: NSClipView?
    private let clipOrigin: CGPoint?
    private var monitors: [Any] = []
    var onDismiss: (() -> Void)?
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { editing && parent?.canBecomeKey == true }

    init(view: NSView, editing: Bool, host: NSWindow, anchor: CGRect, clip: NSClipView?, theme: Theme) {
        self.editing = editing
        self.clip = clip
        clipOrigin = clip?.bounds.origin
        let screen = host.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? host.frame
        let frame = Self.position(size: view.frame.size, anchor: anchor, screen: screen, gap: theme.component(.editorLinkFieldGap))
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        appearance = host.effectiveAppearance
        let surface = NSView(frame: CGRect(origin: .zero, size: frame.size))
        surface.wantsLayer = true
        surface.layer?.cornerRadius = theme.shape(.windowRadius)
        surface.layer?.masksToBounds = true
        appearance?.performAsCurrentDrawingAppearance {
            surface.layer?.backgroundColor = theme.nsColor(.surface).withAlphaComponent(1).cgColor
            surface.layer?.borderWidth = theme.component(.valueMenuBorder)
            surface.layer?.borderColor = theme.nsColor(.guide).cgColor
        }
        contentView = surface
        surface.addSubview(view)
        view.frame = surface.bounds
        view.layoutSubtreeIfNeeded()
        setFrame(frame, display: false)
        host.addChildWindow(self, ordered: .above)
        if host.isVisible {
            if canBecomeKey { makeKeyAndOrderFront(nil) } else { orderFront(nil) }
        }
        let center = NotificationCenter.default
        for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, NSWindow.didMoveNotification,
                     NSWindow.didResizeNotification] {
            center.addObserver(self, selector: #selector(requestDismiss), name: name, object: host)
        }
        center.addObserver(self, selector: #selector(requestDismiss), name: NSApplication.didResignActiveNotification, object: NSApp)
        center.addObserver(self, selector: #selector(requestDismiss), name: NSWindow.didResignKeyNotification, object: self)
        if let clip {
            clip.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: clip)
        }
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: mouse, handler: { [weak self] event in
            if let self, event.window !== self { self.requestDismiss() }
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mouse, handler: { [weak self] _ in self?.requestDismiss() }) {
            monitors.append(global)
        }
    }

    static func position(size: CGSize, anchor: CGRect, screen: CGRect, gap: CGFloat) -> CGRect {
        let x = max(screen.minX, min(anchor.minX, screen.maxX - size.width))
        let below = anchor.minY - gap - size.height
        let y = below >= screen.minY ? below : min(anchor.maxY + gap, screen.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    @objc private func boundsChanged() {
        if clip?.bounds.origin != clipOrigin { requestDismiss() }
    }
    @objc private func requestDismiss() { onDismiss?() }
    override func cancelOperation(_ sender: Any?) {
        let host = isKeyWindow ? parent : nil
        requestDismiss()
        host?.makeKey()
    }
    func dismiss() {
        onDismiss = nil
        NotificationCenter.default.removeObserver(self)
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        parent?.removeChildWindow(self)
        orderOut(nil)
        contentView = nil
        close()
    }
}

final class LinkInfoBar: NSView {
    let copyButton = CodeCopyButton()
    let editButton = CodeCopyButton()
    var onHover: ((Bool) -> Void)?

    init(address: String, theme: Theme) {
        let side = theme.component(.iconButton)
        let padding = theme.space(.sp1)
        let width = theme.component(.linkFieldWidth)
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: side + 2 * padding))
        let label = NSTextField(labelWithString: address)
        label.font = theme.nsFont(.ui)
        label.textColor = theme.nsColor(.text2)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        let inset = theme.component(.editorLinkFieldPadX)
        let available = width - 2 * side - padding - 2 * inset
        label.frame = CGRect(x: inset, y: ((bounds.height - label.intrinsicContentSize.height) / 2).rounded(),
                             width: available, height: label.intrinsicContentSize.height)
        addSubview(label)
        for (index, button) in [copyButton, editButton].enumerated() {
            button.apply(theme: theme, tint: theme.nsColor(.text2), symbol: index == 0 ? "doc.on.doc" : "pencil")
            button.setAccessibilityLabel(index == 0 ? "링크 주소 복사" : "링크 고치기")
            button.setVisible(true, duration: 0, timing: theme.motion.timingFunction)
            button.frame = CGRect(x: width - padding - CGFloat(2 - index) * side, y: padding, width: side, height: side)
            addSubview(button)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}
