import AppKit

/// 颜色阵列盘，和 Word 的字体颜色 / 突出显示面板布局一致：
///   字体颜色：[自动] / 主题颜色 10×6 / 标准色 10 / 最近使用 / 其他颜色…
///   突出显示：15 色 5×3 / 无颜色
final class ColorGrid: NSView {
    struct Cell {
        let color: NSColor
        let name: String
        var frame: NSRect = .zero
    }

    enum Extra { case automatic, noColor, moreColors }

    var onPick: ((NSColor) -> Void)?
    var onExtra: ((Extra) -> Void)?

    private var cells: [Cell] = []
    private var labels: [(String, NSPoint)] = []
    private var extras: [(Extra, String, NSRect)] = []
    private var hoverCell: Int?
    private var hoverExtra: Int?
    private var tracking: NSTrackingArea?
    private let size: NSSize

    private static let cell: CGFloat = 17
    private static let gap: CGFloat = 4

    /// 字体颜色面板。theme 是 10 个主题色（显示顺序）。
    init(fontColorsWithTheme theme: [NSColor], recents: [NSColor], first: (Extra, String) = (.automatic, "自动")) {
        let c = Self.cell, g = Self.gap
        let gridW = 10 * c + 9 * g
        var y: CGFloat = 0
        var cells: [Cell] = []
        var labels: [(String, NSPoint)] = []
        var extras: [(Extra, String, NSRect)] = []

        extras.append((first.0, first.1, NSRect(x: 0, y: y, width: gridW, height: 24)))
        y += 30
        labels.append(("主题颜色", NSPoint(x: 2, y: y)))
        y += 18
        // 第一行主题色本身，下面 5 行深浅，和 Word 一样第一行与下面隔开一点
        for (col, base) in theme.enumerated() {
            cells.append(Cell(color: base, name: Palette.themeNames[col],
                              frame: NSRect(x: CGFloat(col) * (c + g), y: y, width: c, height: c)))
        }
        y += c + 6
        let shades = theme.map(Palette.shades(of:))
        for row in 0..<5 {
            for col in 0..<10 {
                let (color, desc) = shades[col][row]
                cells.append(Cell(color: color, name: "\(Palette.themeNames[col])，\(desc)",
                                  frame: NSRect(x: CGFloat(col) * (c + g), y: y, width: c, height: c)))
            }
            y += c + 1          // 深浅列之间紧挨着，和 Word 一样
        }
        y += 8
        labels.append(("标准色", NSPoint(x: 2, y: y)))
        y += 18
        for (col, (color, name)) in Palette.standardColors.enumerated() {
            cells.append(Cell(color: color, name: name, frame: NSRect(x: CGFloat(col) * (c + g), y: y, width: c, height: c)))
        }
        y += c + 8
        if !recents.isEmpty {
            labels.append(("最近使用的颜色", NSPoint(x: 2, y: y)))
            y += 18
            for (col, color) in recents.prefix(10).enumerated() {
                cells.append(Cell(color: color, name: "#" + color.hexString,
                                  frame: NSRect(x: CGFloat(col) * (c + g), y: y, width: c, height: c)))
            }
            y += c + 8
        }
        extras.append((.moreColors, "其他颜色…", NSRect(x: 0, y: y, width: gridW, height: 24)))
        y += 24

        self.cells = cells
        self.labels = labels
        self.extras = extras
        self.size = NSSize(width: gridW, height: y)
        super.init(frame: NSRect(origin: .zero, size: size))
        commonInit()
    }

    /// 突出显示面板。
    init(highlights: [(NSColor, String)]) {
        let c: CGFloat = 22, g: CGFloat = 5
        let gridW = 5 * c + 4 * g
        var cells: [Cell] = []
        for (i, (color, name)) in highlights.enumerated() {
            let row = i / 5, col = i % 5
            cells.append(Cell(color: color, name: name, frame: NSRect(x: CGFloat(col) * (c + g), y: CGFloat(row) * (c + g), width: c, height: c)))
        }
        let y = 3 * (c + g) + 4
        self.cells = cells
        self.extras = [(.noColor, "无颜色", NSRect(x: 0, y: y, width: gridW, height: 24))]
        self.size = NSSize(width: gridW, height: y + 24)
        super.init(frame: NSRect(origin: .zero, size: size))
        commonInit()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func commonInit() {
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let hc = cells.firstIndex { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }
        let he = extras.firstIndex { $0.2.contains(p) }
        if hc != hoverCell || he != hoverExtra {
            hoverCell = hc
            hoverExtra = he
            toolTip = hc.map { cells[$0].name }
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverCell = nil
        hoverExtra = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = cells.firstIndex(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }) {
            onPick?(cells[i].color)
        } else if let e = extras.first(where: { $0.2.contains(p) }) {
            onExtra?(e.0)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                                                         .foregroundColor: NSColor.secondaryLabelColor]
        for (t, p) in labels { (t as NSString).draw(at: p, withAttributes: labelAttrs) }

        let border = NSColor.labelColor.withAlphaComponent(0.18)
        for (i, cell) in cells.enumerated() {
            cell.color.setFill()
            cell.frame.fill()
            border.setStroke()
            NSBezierPath(rect: cell.frame.insetBy(dx: 0.25, dy: 0.25)).stroke()
            if hoverCell == i {
                let hp = NSBezierPath(rect: cell.frame.insetBy(dx: -1.5, dy: -1.5))
                hp.lineWidth = 2
                NSColor.controlAccentColor.setStroke()
                hp.stroke()
            }
        }

        for (i, (kind, title, frame)) in extras.enumerated() {
            if hoverExtra == i {
                NSColor.labelColor.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4).fill()
            }
            var x = frame.minX + 6
            if kind != .moreColors {
                let sw = NSRect(x: x, y: frame.midY - 7, width: 14, height: 14)
                if kind == .automatic { NSColor.black.setFill(); sw.fill() } else {
                    NSColor.white.setFill(); sw.fill()
                    NSColor.systemRed.setStroke()
                    let slash = NSBezierPath()
                    slash.move(to: NSPoint(x: sw.minX + 1, y: sw.maxY - 1))
                    slash.line(to: NSPoint(x: sw.maxX - 1, y: sw.minY + 1))
                    slash.lineWidth = 1.5
                    slash.stroke()
                }
                border.setStroke()
                NSBezierPath(rect: sw.insetBy(dx: 0.25, dy: 0.25)).stroke()
                x = sw.maxX + 8
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
            let s = (title as NSString).size(withAttributes: attrs)
            (title as NSString).draw(at: NSPoint(x: x, y: frame.midY - s.height / 2), withAttributes: attrs)
        }
    }
}
