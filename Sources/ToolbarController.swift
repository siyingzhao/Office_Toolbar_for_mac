import AppKit
import ApplicationServices

/// 决定浮动工具栏什么时候出现、什么时候消失。
///
/// 出现：Office 在前台，在文档内容区拖选（移动超过 4px）或双击/三击后松开，且确实选中了内容。
///       松开鼠标后立即在后台读取选区，读到就显示（通常 3–8ms，没有固定等待）。
///
/// 消失（规则固定，不再和下拉面板抢事件）：
///   1. 在工具栏和下拉面板以外按下鼠标；
///   2. 打字（字母、数字、回车、删除、方向键）、滚动页面、按 Esc；
///   3. 还没碰过工具栏时，鼠标离开超过 hideDistance。碰过一次（点按钮、开下拉）之后就固定住，不再淡出。
///
/// 不消失：
///   - ⌘B 这类带 ⌘ 的快捷键：工具栏留着，按钮状态同步刷新；
///   - 切到别的应用：先收起来，切回来时选区没变就在原位置重新出现。
///
/// 能耗：工具栏隐藏时只监听鼠标按下/松开和按键，不监听鼠标移动，没有定时器。
final class ToolbarController {
    var enabled = true { didSet { if !enabled { hide(keepForReturn: false) } } }
    var onPainterChange: ((Bool) -> Void)?

    let link = OfficeLink()
    private let hitTester = HitTester()
    private var views: [OfficeKind: ToolbarView] = [:]
    private var panels: [OfficeKind: ToolbarPanel] = [:]
    private var visible: (kind: OfficeKind, pid: pid_t)?

    private var baseMonitor: Any?
    private var moveMonitor: Any?
    private var downPoint: NSPoint = .zero
    private var dropdownOpen = false
    private var pinned = false                  // 碰过工具栏后为 true
    private var painterArmed: (kind: OfficeKind, pid: pid_t)?
    private var shownKey: [Int]?
    private var request = 0                     // 递增，丢弃过期的后台读取结果
    private var themeCache: [pid_t: [NSColor]] = [:]

    /// 切走时记下工具栏位置和选区，切回来时选区没变就原样恢复。
    private var parked: (kind: OfficeKind, pid: pid_t, key: [Int], origin: NSPoint, pinned: Bool)?

    private let fadeStart: CGFloat = 40
    private let hideDistance: CGFloat = 220

    func start() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        baseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] e in self?.handle(e) }

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.appActivated(app)
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.link.forget(pid: app.processIdentifier)
            self?.themeCache[app.processIdentifier] = nil
            if self?.visible?.pid == app.processIdentifier { self?.hide(keepForReturn: false) }
        }

        // 空闲时预热：和前台 Office 建立连接、读字体目录，第一次用就不卡
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if let f = self?.link.frontmost { self?.link.warmUp(f.kind, f.pid) }
            FontCatalog.shared.load()
        }
    }

    func stop() {
        hide(keepForReturn: false)
        if let baseMonitor { NSEvent.removeMonitor(baseMonitor) }
        baseMonitor = nil
    }

    // MARK: 事件

    private var toolbarFrame: NSRect? { visible.flatMap { panels[$0.kind]?.frame } }

    private func isOverOurWindows(_ p: NSPoint) -> Bool {
        if let f = toolbarFrame, f.contains(p) { return true }
        if let d = Dropdown.current, d.panel.frame.contains(p) { return true }
        return false
    }

    private func handle(_ e: NSEvent) {
        guard enabled else { return }
        let p = NSEvent.mouseLocation
        switch e.type {
        case .leftMouseDown:
            downPoint = p
            if isOverOurWindows(p) { return }
            request += 1                         // 只有点在 Office 里才作废进行中的读取
            Dropdown.closeCurrent()
            hide(keepForReturn: false)
            if let f = link.frontmost, let cg = e.cgEvent?.location { hitTester.begin(at: cg, pid: f.pid) }

        case .rightMouseDown, .otherMouseDown:
            if isOverOurWindows(p) { return }
            Dropdown.closeCurrent()
            hide(keepForReturn: false)

        case .scrollWheel:
            // 在下拉列表里滚动不算；在文档里滚动收起
            if let d = Dropdown.current, d.panel.frame.contains(p) { return }
            if let f = toolbarFrame, f.contains(p) { return }
            Dropdown.closeCurrent()
            hide(keepForReturn: false)

        case .keyDown:
            handleKey(e)

        case .leftMouseUp:
            guard let f = link.frontmost, !isOverOurWindows(downPoint) else { return }
            let dragged = hypot(p.x - downPoint.x, p.y - downPoint.y) > 4
            guard dragged || e.clickCount >= 2 || painterArmed != nil || f.kind.showsOnSingleClick else { return }
            let req = request
            if dragged {
                // 拖动开始的位置是滚动条、标题栏、功能区时不弹出
                hitTester.result { [weak self] inContent in
                    guard let self, req == self.request, inContent != false else { return }
                    self.showIfSelected(f.kind, f.pid, at: p, req: req)
                }
            } else {
                showIfSelected(f.kind, f.pid, at: p, req: req)
            }

        case .mouseMoved, .leftMouseDragged:
            if visible != nil, !dropdownOpen, !pinned { fade(for: p) }

        default:
            break
        }
    }

    private func handleKey(_ e: NSEvent) {
        if e.keyCode == 53 {                                    // Esc
            if painterArmed != nil { disarmPainter() }
            Dropdown.closeCurrent()
            hide(keepForReturn: false)
            return
        }
        guard visible != nil else { return }
        let mods = e.modifierFlags.intersection([.command, .control])
        if !mods.isEmpty {
            // ⌘B / ⌘I / ⌘U 等快捷键：工具栏留着，稍后同步按钮状态
            if let v = visible {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.refresh(v.kind, v.pid) }
            }
            return
        }
        // 只按了修饰键（Shift 等）不算打字
        if [56, 60, 58, 61, 59, 62, 55, 54, 57, 63].contains(e.keyCode) { return }
        // 下拉列表打开时，方向键和回车交给列表，不收起
        if dropdownOpen { return }
        hide(keepForReturn: false)
    }

    private func appActivated(_ app: NSRunningApplication?) {
        guard let app else { return }
        if app.processIdentifier == getpid() { return }          // 颜色面板让本程序成为前台
        if let k = OfficeKind(bundleID: app.bundleIdentifier) {
            link.warmUp(k, app.processIdentifier)
            restoreIfUnchanged(k, app.processIdentifier)
            return
        }
        if ColorPickerRelay.shared.isActive { return }
        if let v = visible, let panel = panels[v.kind], let key = shownKey {
            parked = (v.kind, v.pid, key, panel.frame.origin, pinned)
        }
        Dropdown.closeCurrent()
        hide(keepForReturn: true)
        disarmPainter()
    }

    // MARK: 显示与隐藏

    private func view(for kind: OfficeKind) -> (ToolbarView, ToolbarPanel) {
        if let v = views[kind], let p = panels[kind] { return (v, p) }
        let v = ToolbarView(kind: kind)
        v.perform = { [weak self] action, refresh in self?.run(action, refresh: refresh) }
        v.onPainter = { [weak self] in self?.armPainter() }
        v.onComment = { [weak self] in self?.insertComment() }
        v.themeColors = { [weak self] in
            guard let self, let vis = visible else { return nil }
            return themeCache[vis.pid]
        }
        v.onInteract = { [weak self] in
            guard let self else { return }
            pinned = true
            if let vis = visible { panels[vis.kind]?.alphaValue = 1 }
        }
        v.onDropdown = { [weak self] open in self?.dropdownOpen = open }
        let p = ToolbarPanel(content: v)
        views[kind] = v
        panels[kind] = p
        return (v, p)
    }

    private func showIfSelected(_ kind: OfficeKind, _ pid: pid_t, at point: NSPoint, req: Int) {
        link.readState(kind, pid) { [weak self] st in
            guard let self, req == request, let st, st.hasSelection,
                  link.frontmost?.pid == pid else { return }
            if let painter = painterArmed, painter.pid == pid {
                link.perform(kind, pid, .pasteFormat)
                disarmPainter()
                return
            }
            present(kind, pid, st, origin: nil, near: point, pinned: false)
        }
    }

    private func present(_ kind: OfficeKind, _ pid: pid_t, _ st: SelectionState, origin: NSPoint?, near point: NSPoint, pinned: Bool) {
        if let v = visible, v.kind != kind { panels[v.kind]?.orderOut(nil) }
        let (view, panel) = view(for: kind)
        view.update(st)
        shownKey = st.key
        visible = (kind, pid)
        self.pinned = pinned
        parked = nil
        panel.fitContent()
        if let origin { panel.setFrameOrigin(origin) } else { panel.place(near: point) }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        if moveMonitor == nil {
            moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in self?.handle(e) }
        }
        // 主题色在后台预取，打开颜色盘时直接用
        if themeCache[pid] == nil {
            link.themeColors(kind, pid) { [weak self] t in if let t { self?.themeCache[pid] = t } }
        }
    }

    private func restoreIfUnchanged(_ kind: OfficeKind, _ pid: pid_t) {
        guard enabled, let p = parked, p.pid == pid, p.kind == kind else { return }
        let req = request
        link.readState(kind, pid) { [weak self] st in
            guard let self, req == request, let st, st.hasSelection, st.key == p.key, link.frontmost?.pid == pid else {
                self?.parked = nil
                return
            }
            present(kind, pid, st, origin: p.origin, near: p.origin, pinned: p.pinned)
        }
    }

    private func fade(for p: NSPoint) {
        guard let v = visible, let panel = panels[v.kind] else { return }
        let d = panel.distance(to: p)
        if d >= hideDistance { hide(keepForReturn: false); return }
        let t = max(0, d - fadeStart) / (hideDistance - fadeStart)
        let a = max(0.15, 1 - t)
        if abs(panel.alphaValue - a) > 0.04 { panel.alphaValue = a }    // 小于 4% 的变化不重新合成窗口
    }

    func hide(keepForReturn: Bool) {
        if !keepForReturn { parked = nil }
        if let moveMonitor { NSEvent.removeMonitor(moveMonitor) }
        moveMonitor = nil
        if let v = visible { panels[v.kind]?.orderOut(nil) }
        visible = nil
        shownKey = nil
        pinned = false
    }

    // MARK: 动作

    private func run(_ action: FormatAction, refresh: Bool) {
        guard let v = visible else { return }
        link.perform(v.kind, v.pid, action, refresh: refresh ? { [weak self] st in
            guard let self, let st, visible?.pid == v.pid else { return }
            views[v.kind]?.update(st)
            shownKey = st.key
        } : nil)
    }

    private func refresh(_ kind: OfficeKind, _ pid: pid_t) {
        link.readState(kind, pid) { [weak self] st in
            guard let self, let st, visible?.pid == pid else { return }
            if !st.hasSelection { hide(keepForReturn: false); return }
            views[kind]?.update(st)
            shownKey = st.key
        }
    }

    private func armPainter() {
        guard let v = visible else { return }
        link.perform(v.kind, v.pid, .copyFormat)
        painterArmed = v
        views[v.kind]?.setPainterActive(true)
        onPainterChange?(true)
        hide(keepForReturn: false)
    }

    private func disarmPainter() {
        guard let p = painterArmed else { return }
        painterArmed = nil
        views[p.kind]?.setPainterActive(false)
        onPainterChange?(false)
    }

    /// Word：优先模拟 ⌘⌥A（光标直接进入批注框），没有辅助功能权限时用 Apple Event 插入空批注。
    private func insertComment() {
        guard let v = visible else { return }
        hide(keepForReturn: false)
        guard AXIsProcessTrusted(),
              let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: 0x00, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 0x00, keyDown: false)
        else {
            link.perform(v.kind, v.pid, .insertComment)
            return
        }
        down.flags = [.maskCommand, .maskAlternate]
        up.flags = [.maskCommand, .maskAlternate]
        down.postToPid(v.pid)
        up.postToPid(v.pid)
    }
}
