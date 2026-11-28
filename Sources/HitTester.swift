import AppKit
import ApplicationServices

/// 按下鼠标时看一眼鼠标下面是什么控件，用来区分“拖选文字”和“拖滚动条 / 拖窗口 / 点功能区按钮”。
/// 用辅助功能接口，在自己的后台队列上做，用户还在拖的时候就已经查完了，不增加松开鼠标后的延迟。
/// 没有辅助功能权限时返回“不确定”，照常弹出（和之前的行为一样）。
final class HitTester {
    private let queue = DispatchQueue(label: "hittest", qos: .userInitiated)
    private var generation = 0          // 只在 queue 上读写
    private var verdict: Bool?          // true = 文档内容区，false = 不是，nil = 不确定

    /// 这些控件上开始的拖动不弹工具栏。
    /// 不含文本框（kAXTextField）：PowerPoint 幻灯片里的文本框就是这个角色，在里面拖选要照常弹出。
    private static let blockedRoles: Set<String> = Set([
        kAXScrollBarRole, kAXValueIndicatorRole, kAXIncrementorRole, kAXSplitterRole,
        kAXButtonRole, kAXMenuButtonRole, kAXPopUpButtonRole, kAXCheckBoxRole, kAXRadioButtonRole,
        kAXTabGroupRole, kAXToolbarRole, kAXSliderRole, kAXMenuBarRole, kAXMenuBarItemRole,
        kAXComboBoxRole, kAXWindowRole, kAXSheetRole, kAXDrawerRole,
    ].map { $0 as String })

    /// 鼠标按下时调用。point 是左上角原点的全局坐标（CGEvent.location）。
    func begin(at point: CGPoint, pid: pid_t) {
        guard AXIsProcessTrusted() else {
            queue.async { self.generation += 1; self.verdict = nil }
            return
        }
        queue.async {
            self.generation += 1
            self.verdict = Self.test(point, pid)
        }
    }

    /// 鼠标松开时调用：等按下时的检测做完，在主线程回调结果。
    func result(_ done: @escaping (Bool?) -> Void) {
        queue.async {
            let v = self.verdict
            DispatchQueue.main.async { done(v) }
        }
    }

    private static func test(_ p: CGPoint, _ pid: pid_t) -> Bool? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success, let el = hit else { return nil }
        // 查自己和往上两层：滚动条的滑块、标题栏里的标题文字都属于不该弹出的区域
        var cur: AXUIElement? = el
        for depth in 0..<3 {
            guard let e = cur else { break }
            if let role = attr(e, kAXRoleAttribute) as? String {
                if blockedRoles.contains(role) {
                    // 窗口本身只在第一层算（点到窗口边框/标题栏）；更上层是窗口很正常
                    if role == kAXWindowRole as String && depth > 0 { return true }
                    return false
                }
            }
            if let parent = attr(e, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() {
                cur = (parent as! AXUIElement)
            } else {
                cur = nil
            }
        }
        return true
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}
