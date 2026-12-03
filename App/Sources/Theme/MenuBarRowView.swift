import AppKit

/// 메뉴 막대 메뉴의 한 줄(spec 4.3, 화면 8): 높이 `row-h`, 왼쪽에 14pt 아이콘, 고르는 중이면 `hover` 바탕.
/// 노트의 더 보기 메뉴와 같은 모양이다. 단축키는 적지 않는다(규칙 4).
package final class MenuBarRowView: NSView {
    private let theme: Theme
    private let highlightView = NSView()
    private let iconView = NSImageView()
    private let label = MenuText(labelWithString: "")
    private var isShowingHighlight = false

    /// - Parameter isEnabled: 거짓이면 고를 수 없는 줄이다. 글자와 아이콘이 `text-3`이고 `hover` 바탕이 깔리지 않는다.
    package init(theme: Theme, title: String, symbolName: String?, iconSize: ComponentToken = .iconLarge, isEnabled: Bool = true) {
        self.theme = theme
        super.init(frame: NSRect(
            x: 0, y: 0, width: theme.component(.menuWidth), height: theme.component(.rowHeight)
        ))
        wantsLayer = true
        autoresizingMask = [.width]
        highlightView.wantsLayer = true
        iconView.image = symbolName.flatMap { theme.symbolImage($0, size: iconSize) }
        iconView.contentTintColor = theme.nsColor(isEnabled ? .text2 : .text3)
        iconView.imageScaling = .scaleNone
        label.stringValue = title
        label.font = theme.nsFont(.body, size: theme.tokens.textStyle(.title).size)
        label.textColor = theme.nsColor(isEnabled ? .text : .text3)
        label.lineBreakMode = .byTruncatingTail
        [highlightView, iconView, label].forEach(addSubview)
        setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) {
        fatalError("코드로만 만든다")
    }

    package override var isFlipped: Bool { true }
    package override var wantsUpdateLayer: Bool { true }

    package override func layout() {
        super.layout()
        let edge = theme.space(.sp1)
        let icon = theme.component(.iconLarge)
        highlightView.frame = bounds.insetBy(dx: edge, dy: 0)
        let contentX = edge + theme.space(.sp2)
        iconView.frame = theme.symbolFrame(NSRect(x: contentX, y: bounds.midY - icon / 2, width: icon, height: icon))
        // 기본 글자 칸의 양쪽 여백과 아이콘이 없는 줄(종료)의 시작점을 유지한다.
        let textInset = edge / 2
        let labelX = contentX + icon + theme.space(.sp2) + textInset
        label.frame = NSRect(x: labelX, y: bounds.minY, width: max(0, bounds.width - contentX - textInset - labelX),
                             height: bounds.height)
    }

    /// 메뉴가 고른 줄을 바꾸면 다시 그리라는 요청이 온다. 그때 바탕을 `dur` 동안 바꾼다(규칙 8).
    /// 줄의 바탕은 불투명한 `surface`다. 메뉴의 반투명 재질 너머가 비쳐 바탕이 탁해지고 글자가 바래지 않게 한다.
    package override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = theme.nsColor(.surface).cgColor
        }
        // 메뉴 위아래 여백도 같은 바탕으로 칠한다. 반투명 여백이 뒤를 비쳐 어두운 띠가 생기지 않게 한다.
        if let surface = layer?.backgroundColor { fillEnclosingMenuBackground(with: surface) }
        highlightView.layer?.cornerRadius = theme.shape(.chipRadius)
        let highlighted = enclosingMenuItem.map { $0.isHighlighted && $0.isEnabled } == true
        guard highlighted != isShowingHighlight else { return }
        isShowingHighlight = highlighted
        var hover = CGColor.clear
        effectiveAppearance.performAsCurrentDrawingAppearance { hover = theme.nsColor(.hover).cgColor }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : theme.motion.duration
            context.timingFunction = theme.motion.timingFunction
            context.allowsImplicitAnimation = true
            highlightView.layer?.backgroundColor = highlighted ? hover : CGColor.clear
        }
    }

    /// 줄 안의 글자와 아이콘이 누름을 가로채지 않게 줄이 통째로 받는다(글자 칸은 제 누름 처리로 뗀 이벤트를 삼킬 수 있다).
    package override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return self
    }

    package override func mouseUp(with event: NSEvent) {
        guard let item = enclosingMenuItem, item.isEnabled, let menu = item.menu else { return }
        menu.cancelTracking()
        menu.performActionForItem(at: menu.index(of: item))
    }
}
