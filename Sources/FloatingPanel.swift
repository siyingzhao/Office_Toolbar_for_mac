import AppKit

/// 不激活、不抢焦点的浮动面板，工具栏和下拉面板共用。
/// 点按钮、滚动字体列表时 Word 一直是前台应用，不会出现窗口闪烁。
class FloatingPanel: NSPanel {
    let effect = NSVisualEffectView()

    init(cornerRadius: CGFloat = 8) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        appearance = ToolbarAppearance.current.nsAppearance

        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        contentView = effect
        updateBorder()

        NotificationCenter.default.addObserver(self, selector: #selector(appearanceChanged),
                                               name: .toolbarAppearanceChanged, object: nil)
    }

    @objc private func appearanceChanged() {
        appearance = ToolbarAppearance.current.nsAppearance
        updateBorder()
    }

    private func updateBorder() {
        let ap = appearance ?? NSApp.effectiveAppearance
        ap.performAsCurrentDrawingAppearance {
            effect.layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 把内容视图放进面板，四周留白。
    func setContent(_ view: NSView, inset: NSEdgeInsets) {
        effect.subviews.forEach { $0.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: inset.left),
            view.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -inset.right),
            view.topAnchor.constraint(equalTo: effect.topAnchor, constant: inset.top),
            view.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -inset.bottom),
        ])
        fitContent()
    }

    func fitContent() {
        effect.layoutSubtreeIfNeeded()
        setContentSize(effect.fittingSize)
    }

    /// 鼠标到面板边缘的距离，在面板内为 0。
    func distance(to p: NSPoint) -> CGFloat {
        let f = frame
        let dx = max(f.minX - p.x, 0, p.x - f.maxX)
        let dy = max(f.minY - p.y, 0, p.y - f.maxY)
        return hypot(dx, dy)
    }

    /// 限制在 point 所在屏幕的可见区域内。
    func clampedOrigin(_ o: NSPoint, near point: NSPoint) -> NSPoint {
        let size = frame.size
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(o.x, vis.minX + 4), vis.maxX - size.width - 4)
        let y = min(max(o.y, vis.minY + 4), vis.maxY - size.height - 4)
        return NSPoint(x: x.rounded(), y: y.rounded())
    }

    /// 屏幕可见区域。
    func visibleFrame(near point: NSPoint) -> NSRect {
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }
}

/// 浮动工具栏窗口。
final class ToolbarPanel: FloatingPanel {
    init(content: NSView) {
        super.init(cornerRadius: 8)
        setContent(content, inset: NSEdgeInsets(top: 4, left: 5, bottom: 4, right: 5))
    }

    /// 放在鼠标松开位置的右上方，超出屏幕时翻到下方。
    func place(near point: NSPoint) {
        let size = frame.size
        let vis = visibleFrame(near: point)
        var y = point.y + 18
        if y + size.height > vis.maxY { y = point.y - size.height - 22 }
        setFrameOrigin(clampedOrigin(NSPoint(x: point.x - 24, y: y), near: point))
    }
}
