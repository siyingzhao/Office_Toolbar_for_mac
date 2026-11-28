import AppKit

/// 下拉面板：从工具栏按钮下方弹出，不激活、不抢焦点。同一时间只开一个。
///
/// 关闭时机统一由 ToolbarController 决定（在 Office 里按下鼠标、按键、切换应用），
/// 这里只处理本进程内的事件：Esc、点在工具栏其他位置。
/// 之前下拉面板和工具栏各自监听全局点击，两边执行先后不固定，所以“有时消失有时不消失”。
final class Dropdown {
    static var current: Dropdown?

    let panel = FloatingPanel(cornerRadius: 7)
    private var onClose: (() -> Void)?
    private var localMonitor: Any?

    static func open(_ content: NSView, below anchor: NSRect, onClose: (() -> Void)? = nil) {
        current?.close()
        let d = Dropdown()
        d.onClose = onClose
        d.panel.setContent(content, inset: NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6))
        let size = d.panel.frame.size
        let vis = d.panel.visibleFrame(near: anchor.origin)
        var y = anchor.minY - size.height - 3
        if y < vis.minY + 4 { y = anchor.maxY + 3 }
        d.panel.setFrameOrigin(d.panel.clampedOrigin(NSPoint(x: anchor.minX, y: y), near: anchor.origin))
        d.panel.orderFrontRegardless()
        d.localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak d] e in
            guard let d else { return e }
            if e.type == .keyDown {
                if e.keyCode == 53 { d.close(); return nil }
                return e
            }
            if e.window !== d.panel { d.close() }
            return e
        }
        current = d
    }

    static func closeCurrent() { current?.close() }

    func close() {
        guard Dropdown.current === self else { return }
        Dropdown.current = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        panel.orderOut(nil)
        panel.contentView = nil
        FontCatalog.shared.releasePreviews()
        let cb = onClose
        onClose = nil
        cb?()
    }
}

// MARK: - 通用列表

/// 可滚动的单列列表，每行自绘。只绘制可见的行，几百个字体滚动也不卡。
final class ListView: NSView {
    struct Row {
        enum Kind { case item, header, separator }
        var kind: Kind = .item
        var title: String = ""
        var detail: String = ""          // 右侧灰字
        var font: NSFont?
        var color: NSColor?
        /// 字体预览图在 FontCatalog 里的序号；有它时用预渲染的图代替文字，不加载字体。
        var preview: Int?
        var checked = false
        var height: CGFloat = 24
        var action: (() -> Void)?
    }

    var rows: [Row] = [] { didSet { relayout() } }

    private var offsets: [CGFloat] = []
    private var hover: Int?
    private var tracking: NSTrackingArea?
    private let width: CGFloat

    init(width: CGFloat) {
        self.width = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 10))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func relayout() {
        var y: CGFloat = 0
        offsets = rows.map { r in defer { y += r.height }; return y }
        setFrameSize(NSSize(width: width, height: y))
        needsDisplay = true
    }

    var totalHeight: CGFloat { (offsets.last ?? 0) + (rows.last?.height ?? 0) }

    func rowFrame(_ i: Int) -> NSRect { NSRect(x: 0, y: offsets[i], width: bounds.width, height: rows[i].height) }

    private func index(at p: NSPoint) -> Int? {
        var lo = 0, hi = rows.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let f = rowFrame(mid)
            if p.y < f.minY { hi = mid - 1 } else if p.y >= f.maxY { lo = mid + 1 } else { return mid }
        }
        return nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        let h = (i.map { rows[$0].kind == .item } ?? false) ? i : nil
        if h != hover {
            if let old = hover { setNeedsDisplay(rowFrame(old)) }
            if let h { setNeedsDisplay(rowFrame(h)) }
            hover = h
        }
    }

    override func mouseExited(with event: NSEvent) {
        if let old = hover { hover = nil; setNeedsDisplay(rowFrame(old)) }
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let i = index(at: convert(event.locationInWindow, from: nil)), rows[i].kind == .item else { return }
        rows[i].action?()
    }

    func scrollToRow(_ i: Int) {
        guard i >= 0, i < rows.count, let clip = enclosingScrollView?.contentView else { return }
        let f = rowFrame(i)
        let y = max(0, min(f.midY - clip.bounds.height / 2, totalHeight - clip.bounds.height))
        clip.scroll(to: NSPoint(x: 0, y: y))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !rows.isEmpty else { return }
        var i = index(at: NSPoint(x: 0, y: max(0, dirtyRect.minY))) ?? 0
        while i < rows.count, offsets[i] < dirtyRect.maxY {
            drawRow(i)
            i += 1
        }
    }

    private func drawRow(_ i: Int) {
        let r = rows[i]
        let f = rowFrame(i)
        switch r.kind {
        case .separator:
            NSColor.separatorColor.setFill()
            NSRect(x: 8, y: f.midY, width: f.width - 16, height: 1).fill()
        case .header:
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                                                        .foregroundColor: NSColor.secondaryLabelColor]
            (r.title as NSString).draw(at: NSPoint(x: 10, y: f.minY + (f.height - 14) / 2), withAttributes: attrs)
        case .item:
            let hot = hover == i
            if hot {
                NSColor.controlAccentColor.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: f.insetBy(dx: 2, dy: 1), xRadius: 4, yRadius: 4).fill()
            }
            let fg = hot ? NSColor.white : (r.color ?? .labelColor)
            if r.checked {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                                                            .foregroundColor: hot ? NSColor.white : NSColor.controlAccentColor]
                ("✓" as NSString).draw(at: NSPoint(x: 8, y: f.midY - 8), withAttributes: attrs)
            }
            let detailW: CGFloat = r.detail.isEmpty ? 0 : 60
            let textRect = NSRect(x: 26, y: f.minY, width: f.width - 32 - detailW, height: f.height)
            if let p = r.preview, let img = FontCatalog.shared.preview(at: p) {
                drawTinted(img, in: NSRect(x: textRect.minX, y: f.midY - FontCatalog.previewRowHeight / 2,
                                           width: FontCatalog.previewWidth, height: FontCatalog.previewRowHeight),
                           clip: textRect, color: fg)
            } else {
                let font = r.font ?? .systemFont(ofSize: 13)
                let para = NSMutableParagraphStyle()
                para.lineBreakMode = .byTruncatingTail
                let h = ceil(font.ascender - font.descender + font.leading)
                (r.title as NSString).draw(with: NSRect(x: textRect.minX, y: f.midY - h / 2, width: textRect.width, height: h),
                                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                           attributes: [.font: font, .foregroundColor: fg, .paragraphStyle: para])
            }
            if !r.detail.isEmpty {
                let dAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11),
                                                             .foregroundColor: hot ? NSColor.white.withAlphaComponent(0.85) : NSColor.secondaryLabelColor]
                let s = (r.detail as NSString).size(withAttributes: dAttrs)
                (r.detail as NSString).draw(at: NSPoint(x: f.maxX - s.width - 10, y: f.midY - s.height / 2), withAttributes: dAttrs)
            }
        }
    }

    /// 预览图是灰度遮罩（白色 = 文字），按当前颜色填充。
    private func drawTinted(_ mask: CGImage, in rect: NSRect, clip: NSRect, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: clip)
        // 视图是翻转坐标，遮罩要绕 rect 的水平中线上下翻回来
        ctx.translateBy(x: 0, y: rect.midY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: 0, y: -rect.midY)
        ctx.clip(to: rect, mask: mask)
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
    }

    func scrollContainer(maxHeight: CGFloat) -> NSScrollView {
        let sv = NSScrollView()
        sv.drawsBackground = false
        sv.hasVerticalScroller = totalHeight > maxHeight
        sv.autohidesScrollers = true
        sv.scrollerStyle = .overlay
        sv.borderType = .noBorder
        sv.documentView = self
        sv.translatesAutoresizingMaskIntoConstraints = false
        sv.widthAnchor.constraint(equalToConstant: width).isActive = true
        sv.heightAnchor.constraint(equalToConstant: min(totalHeight, maxHeight)).isActive = true
        return sv
    }
}
