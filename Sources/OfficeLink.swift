import AppKit

/// 工具栏和 Office 应用之间的通道。
///
/// 所有 Apple Event 都在一个后台串行队列上发出，主线程从不等待 Office：
/// - 读状态：后台读完后回到主线程回调；
/// - 执行命令：立即返回，命令排队按顺序执行；连续的同类命令（比如快速点几次增大字号）不会丢。
final class OfficeLink {
    private let queue = DispatchQueue(label: "officelink", qos: .userInitiated)
    private var adapters: [pid_t: OfficeAdapter] = [:]       // 只在 queue 上访问

    /// 当前在前台的 Office 应用（主线程读）。
    var frontmost: (kind: OfficeKind, pid: pid_t)? {
        guard let app = NSWorkspace.shared.frontmostApplication, let k = OfficeKind(bundleID: app.bundleIdentifier) else { return nil }
        return (k, app.processIdentifier)
    }

    private func adapter(_ kind: OfficeKind, _ pid: pid_t) -> OfficeAdapter {
        if let a = adapters[pid], a.kind == kind { return a }
        let a = Adapters.make(kind, pid: pid)
        adapters[pid] = a
        return a
    }

    /// 应用退出后清掉它的适配器。
    func forget(pid: pid_t) {
        queue.async { self.adapters[pid] = nil }
    }

    func capabilities(_ kind: OfficeKind) -> Set<Capability> {
        kind.capabilities
    }

    /// 后台读选区状态，结果在主线程回调。
    func readState(_ kind: OfficeKind, _ pid: pid_t, _ done: @escaping (SelectionState?) -> Void) {
        queue.async {
            let s = self.adapter(kind, pid).readState()
            DispatchQueue.main.async { done(s) }
        }
    }

    func readKey(_ kind: OfficeKind, _ pid: pid_t, _ done: @escaping ([Int]?) -> Void) {
        queue.async {
            let k = self.adapter(kind, pid).readKey()
            DispatchQueue.main.async { done(k) }
        }
    }

    /// 执行命令，立即返回。refresh 为 true 时执行完再读一次状态（增减字号、样式等会改变多项格式）。
    func perform(_ kind: OfficeKind, _ pid: pid_t, _ action: FormatAction, refresh: ((SelectionState?) -> Void)? = nil) {
        queue.async {
            let a = self.adapter(kind, pid)
            a.perform(action)
            if let refresh {
                let s = a.readState()
                DispatchQueue.main.async { refresh(s) }
            }
        }
    }

    func themeColors(_ kind: OfficeKind, _ pid: pid_t, _ done: @escaping ([NSColor]?) -> Void) {
        queue.async {
            let t = self.adapter(kind, pid).themeColors()
            DispatchQueue.main.async { done(t) }
        }
    }

    /// 提前和应用建立连接（第一次 Apple Event 要 100ms 左右），之后的读写都在 1–10ms。
    func warmUp(_ kind: OfficeKind, _ pid: pid_t) {
        queue.async { _ = self.adapter(kind, pid).readKey() }
    }

}
