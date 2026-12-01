import AppKit
import Theme

/// 새 링크는 주소만 받고, 기존 링크는 제목과 제거 명령도 보여 준다.
final class LinkField: NSView, NSTextFieldDelegate {
    var onCommit: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onRemove: (() -> Void)?
    private let addressRow: LinkInputRow
    private let titleRow: LinkInputRow
    var input: CommandInputField { addressRow.input }
    var titleInput: CommandInputField { titleRow.input }
    let removeRow: PickerMenuRow
    private let separator: MenuSeparatorView
    private let theme: Theme
    override var isFlipped: Bool { true }

    init(theme: Theme) {
        self.theme = theme
        addressRow = LinkInputRow(theme: theme)
        titleRow = LinkInputRow(theme: theme)
        let trash = theme.symbolImage("trash", size: .menuIcon)?.withSymbolConfiguration(
            .init(paletteColors: [theme.nsColor(.text2)]))
        removeRow = PickerMenuRow(theme: theme, text: "링크 제거", dot: trash, selected: false, command: true)
        separator = MenuSeparatorView(theme: theme)
        super.init(frame: .zero)
        removeRow.onPress = { [weak self] in self?.onRemove?() }
        removeRow.setAccessibilityElement(true)
        removeRow.setAccessibilityRole(.button)
        removeRow.setAccessibilityLabel("링크 제거")
        for (field, label) in [(input, "링크 주소"), (titleInput, "링크 제목")] {
            field.delegate = self
            field.setAccessibilityLabel(label)
        }
        addSubview(addressRow)
        addSubview(titleRow)
        addSubview(separator)
        addSubview(removeRow)
        configure(title: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var address: String {
        get { input.stringValue }
        set { input.stringValue = newValue }
    }

    func selectAddress() {
        guard let editor = input.currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        // 긴 주소를 모두 선택하면 AppKit은 셀보다 넓은 클립의 왼쪽 끝으로 스크롤한다.
        guard let clip = editor.superview as? NSClipView, clip.superview === input,
              editor.frame.width > input.bounds.width, let cell = input.cell else { return }
        let textBounds = cell.titleRect(forBounds: input.bounds)
        clip.scroll(to: CGPoint(x: clip.frame.minX - textBounds.minX, y: clip.bounds.minY))
    }

    func configure(title: String?) {
        titleInput.stringValue = title ?? ""
        for view in [titleRow, separator, removeRow] { view.isHidden = title == nil }
        input.nextKeyView = title == nil ? input : titleInput
        titleInput.nextKeyView = removeRow
        removeRow.nextKeyView = input
        let control = theme.component(.controlHeight)
        let details = title == nil ? 0 : theme.space(.sp1) + control + separator.frame.height + removeRow.frame.height
        frame.size = CGSize(width: theme.component(.linkFieldWidth),
                            height: 2 * theme.space(.sp1) + control + details)
        needsLayout = true
    }

    func apply(theme: Theme, style: EditorStyle) {
        for row in [addressRow, titleRow] {
            row.layer?.backgroundColor = style.surface2.cgColor
            row.layer?.borderColor = style.line.cgColor
            row.layer?.borderWidth = style.borderWidth
        }
        input.apply(font: theme.nsFont(.ui), ink: style.text, placeholder: "https://", placeholderInk: style.text3)
        titleInput.apply(font: theme.nsFont(.body), ink: style.text, placeholder: "링크 제목", placeholderInk: style.text3)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset = theme.space(.sp2)
        let gap = theme.space(.sp1)
        let control = theme.component(.controlHeight)
        addressRow.frame = CGRect(x: inset, y: gap, width: max(0, bounds.width - 2 * inset), height: control)
        titleRow.frame = addressRow.frame.offsetBy(dx: 0, dy: control + gap)
        separator.frame = CGRect(x: 0, y: titleRow.frame.maxY, width: bounds.width, height: separator.frame.height)
        removeRow.frame = CGRect(x: 0, y: separator.frame.maxY, width: bounds.width, height: removeRow.frame.height)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): onCommit?(address)
        case #selector(NSResponder.cancelOperation(_:)): onCancel?()
        case #selector(NSResponder.insertTab(_:)):
            window?.makeFirstResponder(control.nextKeyView)
        case #selector(NSResponder.insertBacktab(_:)):
            window?.makeFirstResponder(control.previousKeyView)
        default: return false
        }
        return true
    }
}

/// 입력 칸의 테두리 안에서 긴 주소의 선택과 가로 스크롤을 그린다.
private final class LinkInputRow: NSView {
    let input: CommandInputField
    private let padding: CGFloat

    init(theme: Theme) {
        input = CommandInputField(theme: theme)
        padding = theme.component(.editorLinkFieldPadX)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = theme.shape(.controlRadius)
        layer?.masksToBounds = true
        addSubview(input)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let height = ceil(input.intrinsicContentSize.height)
        input.frame = CGRect(x: padding, y: ((bounds.height - height) / 2).rounded(),
                             width: max(0, bounds.width - 2 * padding), height: height)
    }
}
