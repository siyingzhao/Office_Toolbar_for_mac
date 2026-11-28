import AppKit

/// 工具栏上的小按钮：SF Symbol 或文字、悬停/按下/开启状态、底部色条、下拉箭头、组合框边框。
/// 自绘 + acceptsFirstMouse，在不激活的面板里一次点击就能触发，不抢 Word 的焦点。
/// 只在状态变化时重绘，静止时零开销。
final class ToolButton: NSView {
    var onPress: ((ToolButton) -> Void)?
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }
    var title: String { didSet { if title != oldValue { needsDisplay = true } } }
    var swatch: NSColor? { didSet { needsDisplay = true } }
    /// 下拉箭头。
    var showsChevron = false
    /// 组合框样式（字体、字号、样式框）：带浅色边框和背景。
    var boxed = false
    var titleFont = NSFont.systemFont(ofSize: 12)

    private let symbolName: String?
    private let tip: String
    private var symbolCache: NSImage?
    private var chevronCache: NSImage?
    private var hovering = false
    private var pressed = false
    private var tracking: NSTrackingArea?

    init(title: String = "", symbol: String? = nil, width: CGFloat = 26, tip: String) {
        self.title = title
        self.symbolName = symbol
        self.tip = tip
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 26))
        toolTip = tip
        setAccessibilityRole(.button)
        setAccessibilityLabel(tip)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        symbolCache = nil
        chevronCache = nil
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { pressed = true; needsDisplay = true }

    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside != pressed { pressed = inside; needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        needsDisplay = true
        if inside { onPress?(self) }
    }

    /// 按钮在屏幕上的位置，用于定位下拉面板。
    var screenFrame: NSRect {
        guard let w = window else { return .zero }
        return w.convertToScreen(convert(bounds, to: nil))
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        let body = bounds.insetBy(dx: 1, dy: 2)
        if boxed {
            NSColor.controlBackgroundColor.withAlphaComponent(0.7).setFill()
            let p = NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4)
            p.fill()
            (hovering || isOn ? NSColor.controlAccentColor.withAlphaComponent(0.8) : NSColor.separatorColor).setStroke()
            p.lineWidth = 1
            p.stroke()
        }

        let bg: NSColor?
        if pressed {
            bg = NSColor.labelColor.withAlphaComponent(0.18)
        } else if isOn && !boxed {
            bg = NSColor.controlAccentColor.withAlphaComponent(hovering ? 0.34 : 0.24)
        } else if hovering && !boxed {
            bg = NSColor.labelColor.withAlphaComponent(0.08)
        } else {
            bg = nil
        }
        if let bg {
            bg.setFill()
            NSBezierPath(roundedRect: body, xRadius: 5, yRadius: 5).fill()
        }

        let chevronW: CGFloat = showsChevron ? 10 : 0
        var content = bounds.insetBy(dx: boxed ? 6 : 3, dy: 0)
        content.size.width -= chevronW
        let lift: CGFloat = swatch == nil ? 0 : 2

        if let img = symbolImage() {
            let s = img.size
            img.draw(in: NSRect(x: (content.midX - s.width / 2).rounded(), y: (bounds.midY - s.height / 2 + lift).rounded(),
                                width: s.width, height: s.height))
        } else if !title.isEmpty {
            let para = NSMutableParagraphStyle()
            para.alignment = boxed ? .left : .center
            para.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: para]
            let h = ceil(titleFont.ascender - titleFont.descender)
            let r = NSRect(x: content.minX, y: (bounds.midY - h / 2 + lift).rounded(), width: content.width, height: h)
            (title as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
        }

        if showsChevron, let c = chevronImage() {
            let s = c.size
            let x = boxed ? bounds.maxX - s.width - 6 : bounds.maxX - chevronW / 2 - s.width / 2 - 1
            c.draw(in: NSRect(x: x.rounded(), y: (bounds.midY - s.height / 2).rounded(), width: s.width, height: s.height))
        }

        if let swatch {
            let r = NSRect(x: (content.midX - 7).rounded(), y: 4, width: 14, height: 3.5)
            swatch.setFill()
            r.fill()
            NSColor.labelColor.withAlphaComponent(0.2).setStroke()
            NSBezierPath(rect: r.insetBy(dx: -0.25, dy: -0.25)).stroke()
        }
    }

    private func symbolImage() -> NSImage? {
        if let symbolCache { return symbolCache }
        guard let symbolName,
              let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: tip)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .medium)) else { return nil }
        symbolCache = tinted(base, .labelColor)
        return symbolCache
    }

    private func chevronImage() -> NSImage? {
        if let chevronCache { return chevronCache }
        guard let base = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .bold)) else { return nil }
        chevronCache = tinted(base, .secondaryLabelColor)
        return chevronCache
    }

    /// 按当前外观把模板图标染成指定颜色，结果缓存，切换外观时重建。
    private func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        var resolved = color
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = NSColor(cgColor: color.cgColor) ?? color
        }
        let out = NSImage(size: img.size)
        out.lockFocus()
        img.draw(in: NSRect(origin: .zero, size: img.size))
        resolved.set()
        NSRect(origin: .zero, size: img.size).fill(using: .sourceAtop)
        out.unlockFocus()
        return out
    }
}

/// 细竖线分隔符。
final class ToolSeparator: NSView {
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 7, height: 26))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 7).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 3, y: 6, width: 1, height: bounds.height - 12).fill()
    }
}
