import AppKit

/// 浮动工具栏的按钮布局，每个应用一套（在 ToolbarController 里按需创建）：
///
///   Word：      [字体▾][字号▾] A+ A− | 格式刷 | [样式▾]
///               B I U | 高亮▾ 字色▾ | 项目符号 编号 | 批注 清除格式
///   PowerPoint：[字体▾][字号▾] A+ A− | 左 中 右
///               B I U | 字色▾ | 项目符号 编号
///   Excel：     [字体▾][字号▾] A+ A− | 左 中 右 | 合并后居中
///               B I U | 填充▾ 字色▾ | 清除格式
final class ToolbarView: NSStackView {
    let kind: OfficeKind

    /// 执行命令。refresh 为 true 时执行完会重新读一次格式（由控制器负责）。
    var perform: ((FormatAction, _ refresh: Bool) -> Void)?
    var onPainter: (() -> Void)?
    var onComment: (() -> Void)?
    /// 当前文档主题色（控制器预先在后台取好，这里同步拿，取不到用 Office 默认主题）。
    var themeColors: (() -> [NSColor]?)?
    /// 用户和工具栏有过交互（点按钮、开下拉），工具栏随之固定，不再随鼠标距离淡出。
    var onInteract: (() -> Void)?
    var onDropdown: ((Bool) -> Void)?

    private let caps: Set<Capability>

    private let fontBtn = ToolButton(title: "", width: 112, tip: "字体")
    private let sizeBtn = ToolButton(title: "", width: 56, tip: "字号")
    private let growBtn = ToolButton(symbol: "textformat.size.larger", tip: "增大字号")
    private let shrinkBtn = ToolButton(symbol: "textformat.size.smaller", tip: "减小字号")
    private let painterBtn = ToolButton(symbol: "paintbrush", tip: "格式刷：点一下，再拖选目标文字（Esc 取消）")
    private let styleBtn = ToolButton(title: "", width: 84, tip: "样式")

    private let boldBtn = ToolButton(symbol: "bold", tip: "加粗")
    private let italicBtn = ToolButton(symbol: "italic", tip: "倾斜")
    private let underlineBtn = ToolButton(symbol: "underline", tip: "下划线")
    private let highlightBtn = ToolButton(symbol: "highlighter", tip: "突出显示")
    private let highlightMenuBtn = ToolButton(width: 14, tip: "选择突出显示颜色")
    private let fillBtn = ToolButton(symbol: "drop.halffull", tip: "填充颜色")
    private let fillMenuBtn = ToolButton(width: 14, tip: "选择填充颜色")
    private let colorBtn = ToolButton(symbol: "character", tip: "字体颜色")
    private let colorMenuBtn = ToolButton(width: 14, tip: "选择字体颜色")
    private let bulletBtn = ToolButton(symbol: "list.bullet", tip: "项目符号")
    private let numberBtn = ToolButton(symbol: "list.number", tip: "编号")
    private let alignBtns: [(Alignment, ToolButton)] = [
        (.left, ToolButton(symbol: "text.alignleft", tip: "左对齐")),
        (.center, ToolButton(symbol: "text.aligncenter", tip: "居中")),
        (.right, ToolButton(symbol: "text.alignright", tip: "右对齐")),
    ]
    private let mergeBtn = ToolButton(symbol: "arrow.left.and.right", tip: "合并后居中")
    private let commentBtn = ToolButton(symbol: "text.bubble", tip: "新建批注")
    private let clearBtn = ToolButton(symbol: "eraser", tip: "清除所有格式")

    private var highlightIndex = 1
    private var fillColor = Palette.standardColors[3].0          // 黄色
    private var fontColor = Palette.standardColors[1].0          // 红色
    private(set) var state = SelectionState()

    init(kind: OfficeKind) {
        self.kind = kind
        self.caps = kind.capabilities
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 2

        for b in [fontBtn, sizeBtn, styleBtn] { b.boxed = true; b.showsChevron = true }
        for b in [highlightMenuBtn, fillMenuBtn, colorMenuBtn] { b.showsChevron = true }
        highlightBtn.swatch = Palette.highlights[0].0
        fillBtn.swatch = fillColor
        colorBtn.swatch = fontColor

        var row1: [NSView] = [fontBtn, sizeBtn, growBtn, shrinkBtn]
        var row2: [NSView] = [boldBtn, italicBtn, underlineBtn, ToolSeparator()]
        switch kind {
        case .word:
            row1 += [ToolSeparator(), painterBtn, ToolSeparator(), styleBtn]
            row2 += [highlightBtn, highlightMenuBtn, colorBtn, colorMenuBtn, ToolSeparator(),
                     bulletBtn, numberBtn, ToolSeparator(), commentBtn, clearBtn]
        case .powerpoint:
            row1 += [ToolSeparator()] + alignBtns.map(\.1)
            row2 += [colorBtn, colorMenuBtn, ToolSeparator(), bulletBtn, numberBtn]
        case .excel:
            row1 += [ToolSeparator()] + alignBtns.map(\.1) + [ToolSeparator(), mergeBtn]
            row2 += [fillBtn, fillMenuBtn, colorBtn, colorMenuBtn, ToolSeparator(), clearBtn]
        }
        addArrangedSubview(row(row1))
        addArrangedSubview(row(row2))
        wire()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func row(_ views: [NSView]) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal
        s.spacing = 1
        return s
    }

    private func send(_ a: FormatAction, refresh: Bool = false) {
        onInteract?()
        perform?(a, refresh)
    }

    private func wire() {
        // 加粗/倾斜/下划线：按钮立即变，命令在后台发出
        boldBtn.onPress = { [weak self] b in
            b.isOn.toggle(); self?.state.bold = b.isOn
            self?.send(.bold(b.isOn))
        }
        italicBtn.onPress = { [weak self] b in
            b.isOn.toggle(); self?.state.italic = b.isOn
            self?.send(.italic(b.isOn))
        }
        underlineBtn.onPress = { [weak self] b in
            b.isOn.toggle(); self?.state.underline = b.isOn
            self?.send(.underline(b.isOn))
        }
        growBtn.onPress = { [weak self] _ in self?.send(.growFont, refresh: true) }
        shrinkBtn.onPress = { [weak self] _ in self?.send(.shrinkFont, refresh: true) }
        bulletBtn.onPress = { [weak self] _ in self?.send(.bullets, refresh: true) }
        numberBtn.onPress = { [weak self] _ in self?.send(.numbering, refresh: true) }
        clearBtn.onPress = { [weak self] _ in self?.send(.clearFormatting, refresh: true) }
        painterBtn.onPress = { [weak self] _ in self?.onInteract?(); self?.onPainter?() }
        commentBtn.onPress = { [weak self] _ in self?.onInteract?(); self?.onComment?() }
        highlightBtn.onPress = { [weak self] _ in
            guard let self else { return }
            send(.highlight(highlightIndex))
        }
        fillBtn.onPress = { [weak self] _ in
            guard let self else { return }
            send(.fill(fillColor))
        }
        colorBtn.onPress = { [weak self] _ in
            guard let self else { return }
            send(.color(fontColor))
        }
        for (a, b) in alignBtns {
            b.onPress = { [weak self] _ in
                guard let self else { return }
                state.alignment = a
                updateAlignButtons()
                send(.align(a))
            }
        }
        mergeBtn.onPress = { [weak self] b in
            guard let self else { return }
            let merging = state.merged != true
            b.isOn = merging
            state.merged = merging
            send(.mergeToggle, refresh: !merging)
            if merging { send(.align(.center), refresh: true) }     // 和 Excel 的“合并后居中”一致
        }

        fontBtn.onPress = { [weak self] b in self?.showFonts(from: b) }
        sizeBtn.onPress = { [weak self] b in self?.showSizes(from: b) }
        styleBtn.onPress = { [weak self] b in self?.showStyles(from: b) }
        highlightMenuBtn.onPress = { [weak self] b in self?.showHighlights(from: b) }
        fillMenuBtn.onPress = { [weak self] b in self?.showFills(from: b) }
        colorMenuBtn.onPress = { [weak self] b in self?.showFontColors(from: b) }
    }

    // MARK: 状态

    func update(_ s: SelectionState) {
        state = s
        boldBtn.isOn = s.bold == true
        italicBtn.isOn = s.italic == true
        underlineBtn.isOn = s.underline == true
        mergeBtn.isOn = s.merged == true
        updateAlignButtons()
        fontBtn.title = fontTitle(s)
        sizeBtn.title = Palette.sizeLabel(s.fontSize)
        styleBtn.title = s.styleName
    }

    private func updateAlignButtons() {
        for (a, b) in alignBtns { b.isOn = state.alignment == a }
    }

    /// 中文字体优先显示；Word 的主题字体（+中文正文）显示成“等线 (中文正文)”，和 Word 的写法一致。
    private func fontTitle(_ s: SelectionState) -> String {
        let cat = FontCatalog.shared
        let ea = s.eastAsianFont
        if ea.isEmpty { return s.latinFont.isEmpty ? "" : cat.displayName(for: s.latinFont) }
        if ea.hasPrefix("+") {
            let theme = cat.displayName(for: ea)
            return s.latinFont.isEmpty ? theme : "\(cat.displayName(for: s.latinFont)) (\(theme))"
        }
        return cat.displayName(for: ea)
    }

    func setPainterActive(_ on: Bool) { painterBtn.isOn = on }
}

// MARK: - 下拉面板

extension ToolbarView {
    private func present(_ content: NSView, from b: ToolButton) {
        onInteract?()
        onDropdown?(true)
        b.isOn = true
        Dropdown.open(content, below: b.screenFrame) { [weak self, weak b] in
            b?.isOn = false
            self?.onDropdown?(false)
        }
    }

    private func closing(_ f: @escaping () -> Void) -> () -> Void {
        { Dropdown.closeCurrent(); f() }
    }

    func showFonts(from b: ToolButton) {
        let cat = FontCatalog.shared
        guard cat.isReady else {
            // 字体目录还没读完（只会发生在刚启动的一瞬间），读完再打开
            cat.load { [weak self, weak b] in if let self, let b { self.showFonts(from: b) } }
            return
        }
        let list = ListView(width: 260)
        var rows: [ListView.Row] = []
        let current = Set([state.eastAsianFont, state.latinFont].map { $0.replacingOccurrences(of: " ()", with: "") })
        var currentRow: Int?

        // Excel 没有“+中文正文”这类主题字体写法
        if kind != .excel {
            rows.append(.init(kind: .header, title: "主题字体", height: 22))
            for (label, value, latin) in [("中文标题", "+中文标题", false), ("中文正文", "+中文正文", false),
                                          ("西文标题", "+西文标题", true), ("西文正文", "+西文正文", true)] {
                let on = current.contains(value)
                if on, currentRow == nil { currentRow = rows.count }
                rows.append(.init(title: label, detail: latin ? "西文" : "中文", checked: on,
                                  action: closing { [weak self] in self?.applyFont(value, latin: latin, display: label) }))
            }
        }

        let recents = Recents.fonts.compactMap { f in cat.index(of: f).map { (f, $0) } }
        if !recents.isEmpty {
            if !rows.isEmpty { rows.append(.init(kind: .separator, height: 9)) }
            rows.append(.init(kind: .header, title: "最近使用的字体", height: 22))
            for (_, i) in recents { rows.append(fontRow(i, current)) }
        }

        rows.append(.init(kind: .separator, height: 9))
        rows.append(.init(kind: .header, title: "所有字体", height: 22))
        for i in cat.entries.indices {
            if current.contains(cat.entries[i].family) || current.contains(cat.entries[i].display) { currentRow = rows.count }
            rows.append(fontRow(i, current))
        }
        list.rows = rows
        present(list.scrollContainer(maxHeight: 420), from: b)
        if let r = currentRow { list.scrollToRow(r) }
    }

    private func fontRow(_ i: Int, _ current: Set<String>) -> ListView.Row {
        let e = FontCatalog.shared.entries[i]
        let on = current.contains(e.family) || current.contains(e.display)
        let detail = e.display != e.family && e.family.count <= 14 ? e.family : ""
        // Excel 一个单元格只有一个字体名，中西文都用同一个
        let latin = kind == .excel ? false : !e.isCJK
        return .init(title: e.display, detail: detail, preview: i, checked: on, height: 26,
                     action: closing { [weak self] in self?.applyFont(e.family, latin: latin, display: e.display) })
    }

    private func applyFont(_ family: String, latin: Bool, display: String) {
        if family.hasPrefix("+") {
            send(latin ? .latinFont(family) : .eastAsianFont(family), refresh: true)
        } else {
            Recents.addFont(family)
            send(latin ? .latinFont(family) : .font(family), refresh: true)
        }
        fontBtn.title = display
    }

    func showSizes(from b: ToolButton) {
        let list = ListView(width: 150)
        var rows: [ListView.Row] = []
        var currentRow: Int?
        let half = caps.contains(.halfPointSizes)
        func isCurrent(_ pt: Double) -> Bool { state.fontSize.map { abs($0 - pt) < 0.01 } ?? false }
        for (label, pt) in Palette.chineseSizes where half || pt == pt.rounded() {
            if isCurrent(pt), currentRow == nil { currentRow = rows.count }
            rows.append(.init(title: label, detail: String(format: "%g 磅", pt), checked: isCurrent(pt), height: 22,
                              action: closing { [weak self] in self?.applySize(pt) }))
        }
        rows.append(.init(kind: .separator, height: 9))
        for pt in Palette.pointSizes where half || pt == pt.rounded() {
            if isCurrent(pt), currentRow == nil { currentRow = rows.count }
            rows.append(.init(title: String(format: "%g", pt), checked: isCurrent(pt), height: 22,
                              action: closing { [weak self] in self?.applySize(pt) }))
        }
        list.rows = rows
        present(list.scrollContainer(maxHeight: 400), from: b)
        if let r = currentRow { list.scrollToRow(r) }
    }

    private func applySize(_ pt: Double) {
        state.fontSize = pt
        sizeBtn.title = Palette.sizeLabel(pt)
        send(.fontSize(pt))
    }

    func showStyles(from b: ToolButton) {
        let list = ListView(width: 200)
        list.rows = Palette.styles.enumerated().map { i, s in
            let p = s.preview
            var font = NSFont.systemFont(ofSize: p.size, weight: p.weight)
            if p.italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            return .init(title: s.label, font: font, color: p.color, checked: state.styleName == s.label,
                         height: max(26, p.size + 12),
                         action: closing { [weak self] in
                             self?.styleBtn.title = s.label
                             self?.send(.style(i + 1), refresh: true)
                         })
        }
        present(list.scrollContainer(maxHeight: 460), from: b)
    }

    func showHighlights(from b: ToolButton) {
        let grid = ColorGrid(highlights: Palette.highlights)
        grid.onPick = { [weak self] c in
            guard let self, let i = Palette.highlights.firstIndex(where: { $0.0 == c }) else { return }
            Dropdown.closeCurrent()
            highlightIndex = i + 1
            highlightBtn.swatch = c
            send(.highlight(highlightIndex))
        }
        grid.onExtra = { [weak self] _ in
            Dropdown.closeCurrent()
            self?.send(.highlight(Palette.noHighlightIndex))
        }
        present(grid, from: b)
    }

    func showFills(from b: ToolButton) {
        let theme = themeColors?().map(Palette.themeForDisplay) ?? Palette.defaultTheme
        let grid = ColorGrid(fontColorsWithTheme: theme, recents: Recents.colors, first: (.noColor, "无填充"))
        grid.onPick = { [weak self] c in
            guard let self else { return }
            Dropdown.closeCurrent()
            fillColor = c
            fillBtn.swatch = c
            Recents.addColor(c)
            send(.fill(c))
        }
        grid.onExtra = { [weak self] e in
            Dropdown.closeCurrent()
            switch e {
            case .noColor: self?.send(.fill(nil))
            case .moreColors:
                guard let self else { return }
                ColorPickerRelay.shared.begin(initial: fillColor) { [weak self] c in
                    self?.fillColor = c
                    self?.fillBtn.swatch = c
                    Recents.addColor(c)
                    self?.send(.fill(c))
                }
            case .automatic: break
            }
        }
        present(grid, from: b)
    }

    func showFontColors(from b: ToolButton) {
        let theme = themeColors?().map(Palette.themeForDisplay) ?? Palette.defaultTheme
        let grid = ColorGrid(fontColorsWithTheme: theme, recents: Recents.colors)
        grid.onPick = { [weak self] c in
            Dropdown.closeCurrent()
            self?.applyColor(c)
        }
        grid.onExtra = { [weak self] e in
            Dropdown.closeCurrent()
            switch e {
            case .automatic: self?.send(.autoColor)
            case .moreColors:
                guard let self else { return }
                ColorPickerRelay.shared.begin(initial: fontColor) { [weak self] c in self?.applyColor(c) }
            case .noColor: break
            }
        }
        present(grid, from: b)
    }

    private func applyColor(_ c: NSColor) {
        fontColor = c
        colorBtn.swatch = c
        Recents.addColor(c)
        send(.color(c))
    }
}

/// 系统颜色面板的中转。拖动取色时颜色连续变化，停下 0.25s 后才应用一次。
final class ColorPickerRelay: NSObject {
    static let shared = ColorPickerRelay()
    private var handler: ((NSColor) -> Void)?
    private var pending: DispatchWorkItem?
    /// 颜色面板打开期间本程序会成为前台，控制器据此不收起工具栏。
    private(set) var isActive = false

    func begin(initial: NSColor, _ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        isActive = true
        let p = NSColorPanel.shared
        p.showsAlpha = false
        p.color = initial
        p.setTarget(self)
        p.setAction(#selector(changed(_:)))
        p.isContinuous = true
        p.appearance = ToolbarAppearance.current.nsAppearance
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: p)
        NSApp.activate(ignoringOtherApps: true)
        p.orderFrontRegardless()
        p.makeKey()
    }

    @objc private func changed(_ sender: NSColorPanel) {
        pending?.cancel()
        let c = sender.color
        let w = DispatchWorkItem { [weak self] in self?.handler?(c) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    @objc private func closed() {
        isActive = false
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: NSColorPanel.shared)
    }
}
