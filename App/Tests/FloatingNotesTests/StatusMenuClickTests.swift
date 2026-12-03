import AppKit
import Testing
import Theme
@testable import FloatingNotes

/// 메뉴 막대 메뉴의 줄을 실제 뗀 이벤트로 누른다. 열린 메뉴는 AppKit이 따로 돌리는 추적 루프라 띄우지 않고,
/// 메뉴가 줄 뷰에 하는 일(그 점의 뷰 찾기, 뗀 이벤트 건네기)을 그대로 한다.
@MainActor
@Suite struct StatusMenuClickTests {
    private let theme: Theme

    init() throws {
        theme = try Theme.bundled()
    }

    private let up = NSEvent.mouseEvent(
        with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 0
    )!

    @Test func everyEnabledRowActsOnceWhereverItIsPressed() {
        let menu = NSMenu()
        var chosen: [StatusMenuAction] = []
        StatusMenuBuilder(theme: theme).fill(menu, with: StatusMenuModel.entries(areNotesHidden: false)) {
            chosen.append($0)
        }
        for item in menu.items where !item.isSeparatorItem {
            let row = try! #require(item.view as? MenuBarRowView)
            row.layoutSubtreeIfNeeded()
            for x in stride(from: 1.0, through: row.bounds.width - 1, by: 9) {
                #expect(row.hitTest(NSPoint(x: x, y: row.bounds.midY)) === row)
            }
            let before = chosen.count
            row.mouseUp(with: up)
            #expect(chosen.count == before + (item.isEnabled ? 1 : 0), "\(item.title)")
        }
        #expect(chosen.count == menu.items.filter { !$0.isSeparatorItem && $0.isEnabled }.count)
    }

    @Test func renderedBaselineAndSymbolShareTheRowCenter() throws {
        _ = FontRegistrar.registerBundledFonts()
        let font = theme.nsFont(.body, size: theme.tokens.textStyle(.title).size)
        let symbols = StatusMenuModel.entries(areNotesHidden: false).compactMap { entry -> String? in
            guard case .item(_, let symbol, _) = entry else { return nil }
            return symbol
        }
        let scale: CGFloat = 2
        let size = NSSize(width: theme.component(.menuWidth), height: theme.component(.rowHeight))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        let root = try #require(window.contentView)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = size

        func inkRows(in columns: Range<Int>) throws -> ClosedRange<Int> {
            let rows = (0..<bitmap.pixelsHigh).filter { y in
                columns.contains { x in
                    guard let color = bitmap.colorAt(x: x, y: y) else { return false }
                    return color.alphaComponent > 0.5 && color.redComponent < 0.7
                }
            }
            let first = try #require(rows.first)
            let last = try #require(rows.last)
            return first...last
        }
        let iconEnd = theme.space(.sp1) + theme.space(.sp2) + theme.component(.iconLarge)
        let split = Int((iconEnd + theme.space(.sp2) / 2) * scale)
        for symbol in symbols {
            // H의 평평한 아래 획은 기준선에서 끝난다.
            let row = MenuBarRowView(theme: theme, title: "H", symbolName: symbol)
            root.addSubview(row)
            defer { row.removeFromSuperview() }
            root.layoutSubtreeIfNeeded()
            root.cacheDisplay(in: row.frame, to: bitmap)
            let glyph = try inkRows(in: split..<bitmap.pixelsWide)
            let icon = try inkRows(in: 0..<split)
            let baseline = CGFloat(glyph.upperBound + 1) / scale
            let iconCenter = CGFloat(icon.lowerBound + icon.upperBound + 1) / (2 * scale)
            #expect(abs(baseline - (row.bounds.midY + font.capHeight / 2)) <= 0.5 / scale, "\(symbol)")
            #expect(abs(iconCenter - row.bounds.midY) <= 0.5, "\(symbol)")
        }
    }

    /// 줄과 구분선은 불투명한 `surface` 바탕이다(메뉴의 반투명 재질이 비쳐 바탕이 탁해지지 않게).
    @Test func rowsAndSeparatorsPaintAnOpaqueSurface() throws {
        let menu = NSMenu()
        StatusMenuBuilder(theme: theme).fill(menu, with: StatusMenuModel.entries(areNotesHidden: false)) { _ in }
        let separators = menu.items.filter(\.isSeparatorItem)
        #expect(separators.allSatisfy { $0.view is MenuBarSeparatorView })
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for view in menu.items.compactMap(\.view) {
                view.appearance = NSAppearance(named: appearance)
                view.updateLayer()
                let color = try #require(view.layer?.backgroundColor)
                #expect(color.alpha == 1, "\(view)")
            }
        }
    }
}
