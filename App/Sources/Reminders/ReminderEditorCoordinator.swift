import AppKit
import SwiftUI
import Observation
import Models
import Store
import Theme

public final class ReminderEditorCoordinator: NSObject, NSPopoverDelegate {
    private let notes: any NoteStoring
    private let theme: Theme
    private var popover: NSPopover?
    private var preview: ReminderPreviewPanel?
    private weak var originWindow: NSWindow?
    private weak var originResponder: NSResponder?
    private weak var anchorView: NSView?
    private var outsideClickMonitor: Any?
    private var sizeAnimation: Task<Void, Never>?
    public var allowsKeyWindows = true
    public var displayOptions = NoteDisplayOptions() { didSet { model?.displayOptions = displayOptions } }
    public var calendarChoices: (ScheduleItem.Kind) -> [CalendarChoice] = { _ in [] }
    public var destination: (ScheduleItem) -> ScheduleDestination? = { _ in nil }
    public private(set) var model: ReminderEditorModel?
    public var onSave: (@MainActor (NoteID, String, Bool) -> Void)?
    public private(set) var contentView: NSView?
    public init(notes: any NoteStoring, theme: Theme) { self.notes = notes; self.theme = theme }
    public func show(_ id: NoteID, anchor: NSView, selectedID: String? = nil) throws {
        dismiss(restoringFocus: false)
        let model = try ReminderEditorModel(noteID: id, notes: notes)
        guard !model.listItems.isEmpty else { return }
        model.onSave = onSave
        model.select(selectedID.flatMap { id in model.listItems.contains { $0.id == id } ? id : nil })
        model.displayOptions = displayOptions
        model.calendarChoices = calendarChoices
        model.destination = destination
        self.model = model
        let view = ScheduleHostingView(rootView: ReminderEditorView(model: model, theme: theme, close: { [weak self] in self?.close() }))
        view.showsPassiveCaret = !allowsKeyWindows
        let size = view.fittingSize
        view.frame = NSRect(origin: .zero, size: size)
        contentView = view
        originWindow = anchor.window
        originResponder = anchor.window?.firstResponder
        anchorView = anchor
        if !allowsKeyWindows {
            let panel = ReminderPreviewPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = view
            panel.isOpaque = false
            panel.backgroundColor = .clear
            view.wantsLayer = true
            view.layer?.cornerRadius = theme.shape(.windowRadius)
            view.layer?.masksToBounds = true
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            positionPreview(panel, size: size)
            panel.orderFrontRegardless()
            preview = panel
        } else {
            let value = NSPopover()
            // 일정 창의 크기는 내용의 크기 제약이 아니라 resize가 정한다(dur 동안 늘고 준다).
            // 내용은 위에 붙어 있어 크기가 바뀌는 동안 위쪽 줄이 제자리에 있다.
            let container = NSView(frame: NSRect(origin: .zero, size: size))
            container.clipsToBounds = true
            container.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
            value.contentViewController = NSViewController()
            value.contentViewController?.view = container
            value.contentSize = size
            value.behavior = .applicationDefined
            value.delegate = self
            popover = value
            // 점 단추(NSButton)는 좌표가 뒤집혀 있다. 화면에서 아래쪽 가장자리에 붙인다(21장).
            value.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        }
        view.resetFocus()
        model.onSelectionChange = { [weak view] in view?.resetFocus() }
        observeDismissal()
        trackSize(model)
    }

    private func positionPreview(_ panel: NSPanel, size: CGSize) {
        guard let anchor = anchorView, let window = anchor.window else { panel.setContentSize(size); return }
        let rect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let visible = window.screen?.visibleFrame ?? window.frame
        let x = max(visible.minX, min(rect.midX - size.width / 2, visible.maxX - size.width))
        let below = rect.minY - size.height
        let y = below >= visible.minY ? below : max(visible.minY, min(rect.maxY, visible.maxY - size.height))
        panel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true)
    }

    private func observeDismissal() {
        let center = NotificationCenter.default
        for window in [originWindow, contentView?.window].compactMap({ $0 }) {
            center.addObserver(self, selector: #selector(windowResignedKey(_:)),
                               name: NSWindow.didResignKeyNotification, object: window)
        }
        center.addObserver(self, selector: #selector(windowBecameKey(_:)),
                           name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(focusLeft(_:)),
                           name: NSApplication.didResignActiveNotification, object: NSApp)
        if let originWindow {
            center.addObserver(self, selector: #selector(focusLeft(_:)),
                               name: NSWindow.willCloseNotification, object: originWindow)
        }
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self else { return event }
            // 연 단추를 다시 누르면 닫기만 한다. 누름을 넘기면 단추가 같은 창을 다시 연다.
            if event.type == .leftMouseDown, Self.hits(event, self.anchorView) {
                self.dismiss(restoringFocus: true)
                return nil
            }
            if event.window !== self.contentView?.window { self.dismiss(restoringFocus: false) }
            else if self.model?.datePicker != nil, !Self.hits(event, self.model?.pickerContent) {
                self.model?.datePicker = nil
                if event.type == .leftMouseDown, Self.hits(event, self.model?.pickerAnchor) { return nil }
            }
            return event
        }
    }

    private static func hits(_ event: NSEvent, _ view: NSView?) -> Bool {
        guard let view, let window = view.window, event.window === window, !view.isHiddenOrHasHiddenAncestor else { return false }
        return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }

    @objc private func focusLeft(_ notification: Notification) { dismiss(restoringFocus: false) }

    @objc private func windowBecameKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, !keepsEditorOpen(window), window !== originWindow else { return }
        dismiss(restoringFocus: false)
    }

    @objc private func windowResignedKey(_ notification: Notification) {
        // AppKit은 새 키 창을 지정하기 전에 이전 키 창의 알림을 보낸다.
        DispatchQueue.main.async { [weak self, weak model] in
            guard let self, let model, self.model === model else { return }
            if let key = NSApp.keyWindow, self.keepsEditorOpen(key) { return }
            self.dismiss(restoringFocus: false)
        }
    }

    /// 편집 창 자신이나 여기서 연 메뉴가 키 창이 되어도 편집을 이어 간다.
    /// 행을 직접 그린 NSMenu는 열릴 때 메뉴 창이 키 창이 된다(캘린더와 알림 값 메뉴).
    private func keepsEditorOpen(_ window: NSWindow) -> Bool {
        window === contentView?.window || window.level == .popUpMenu
    }

    private func trackSize(_ model: ReminderEditorModel) {
        withObservationTracking {
            _ = model.listItems; _ = model.selectedID; _ = model.error
            _ = model.datePicker?.choosingMonth
        } onChange: { [weak self, weak model] in
            DispatchQueue.main.async {
                guard let self, let model, self.model === model, let view = self.contentView else { return }
                guard !model.listItems.isEmpty else { self.close(); return }
                let size = view.fittingSize
                if let popover = self.popover { self.resize(popover, to: size) }
                if let preview = self.preview { self.positionPreview(preview, size: size) }
                self.trackSize(model)
            }
        }
    }
    /// 팝오버는 크기 변화를 움직이지 않는다. 02장의 dur와 곡선으로 프레임마다 크기를 옮긴다.
    private func resize(_ popover: NSPopover, to target: CGSize) {
        sizeAnimation?.cancel()
        sizeAnimation = nil
        let start = popover.contentSize
        let duration = theme.motion.duration
        guard start != target else { return }
        guard popover.isShown, duration > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            popover.contentSize = target
            return
        }
        let curve = theme.motion.curve
        let began = ContinuousClock.now
        // 팝오버 자신의 움직임이 켜져 있으면 크기를 바꿀 때마다 안에서 다시 배치해 프레임이 늦어진다.
        popover.animates = false
        sizeAnimation = Task { @MainActor [weak popover] in
            while !Task.isCancelled, let popover {
                let elapsed = (ContinuousClock.now - began) / .seconds(1)
                let progress = curve.progress(at: elapsed / duration)
                func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + ((b - a) * progress).rounded() }
                popover.contentSize = CGSize(width: between(start.width, target.width), height: between(start.height, target.height))
                if elapsed >= duration { popover.animates = true; break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }

    public func close() { dismiss(restoringFocus: true) }

    private func finishComposition() {
        if let editor = contentView?.window?.firstResponder as? NSTextView, editor.hasMarkedText() {
            editor.unmarkText()
        }
    }

    private func dismiss(restoringFocus: Bool) {
        guard model != nil else { return }
        finishComposition()
        let window = originWindow
        let responder = originResponder
        let value = popover
        let panel = preview
        clearPresentation()
        value?.delegate = nil
        value?.close()
        panel?.orderOut(nil)
        if restoringFocus, allowsKeyWindows, let responder { window?.makeFirstResponder(responder) }
    }

    public func popoverWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSPopover, closing === popover { finishComposition() }
    }

    public func popoverDidClose(_ notification: Notification) {
        guard let closing = notification.object as? NSPopover, closing === popover else { return }
        clearPresentation()
    }

    private func clearPresentation() {
        NotificationCenter.default.removeObserver(self)
        sizeAnimation?.cancel()
        sizeAnimation = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        popover = nil
        preview = nil
        contentView = nil
        model = nil
        originWindow = nil
        originResponder = nil
        anchorView = nil
    }

    isolated deinit {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
    }
}
/// 일정 창에는 키 뷰가 생길 때마다 SwiftUI의 래퍼와 필드 편집기도 함께 들어온다.
private final class ScheduleHostingView: NSHostingView<ReminderEditorView> {
    var showsPassiveCaret = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.initialFirstResponder = self
    }

    func resetFocus() {
        window?.makeFirstResponder(nil)
    }

    override func layout() {
        super.layout()
        // 팝오버의 콘텐츠와 필드 편집기의 클립 뷰까지 같은 정책을 적용한다.
        func disableRing(_ view: NSView) {
            if view.focusRingType != .none { view.focusRingType = .none }
            if showsPassiveCaret, let caret = (view as? CommandInputField)?.commandEditor.caret, !caret.forcesVisible {
                caret.forcesVisible = true
            }
            for child in view.subviews { disableRing(child) }
        }
        var root: NSView = self
        while let parent = root.superview { root = parent }
        disableRing(root)
        (window?.firstResponder as? ThinCaretFieldEditor)?.caret?.reposition()
    }
}

private final class ReminderPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
