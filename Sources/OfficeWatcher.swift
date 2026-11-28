import AppKit
import ApplicationServices

/// 统计 Word、PowerPoint、Excel 打开的文档总数。后台监听进程和工具栏都用它。
///
/// 不常驻轮询：
/// - 三个应用都没运行时，只等系统的“应用启动”通知，CPU 为 0；
/// - 有辅助功能权限时订阅应用的窗口创建/关闭事件，事件来了才查一次文档数（直接发 Apple Event，约 1ms）；
/// - 没有权限时退回每 3 秒查一次，只在 Office 运行期间。
final class OfficeWatcher {
    /// 文档总数变化时在主线程回调。nil 表示三个应用都没运行。
    var onChange: ((Int?) -> Void)?
    /// 每次查完都回调（不管数量变没变）。监听进程用它：文档数没变但工具栏不在时（比如关掉最后一个文档、
    /// 又在同一个轮询间隔里新建了一个），也要把工具栏拉起来。
    var onCheck: ((Int?) -> Void)?
    private(set) var total: Int?

    private struct Watched {
        let kind: OfficeKind
        let client: AEClient
        var count: Int?
        var observer: AXObserver?
    }

    private var apps: [pid_t: Watched] = [:]
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "officewatcher", qos: .utility)

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(launched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(terminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for k in OfficeKind.allCases {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: k.bundleID) { attach(app, k) }
        }
        publish()
        check()                 // 已在运行的应用立即查一次，不等 attach 里的延迟查询
    }

    private func office(_ n: Notification) -> (NSRunningApplication, OfficeKind)? {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let k = OfficeKind(bundleID: app.bundleIdentifier) else { return nil }
        return (app, k)
    }

    @objc private func launched(_ n: Notification) {
        guard let (app, k) = office(n) else { return }
        attach(app, k)
    }

    @objc private func terminated(_ n: Notification) {
        guard let (app, _) = office(n) else { return }
        detach(app.processIdentifier)
        publish()
    }

    @objc private func activated(_ n: Notification) {
        guard office(n) != nil else { return }
        scheduleCheck(after: 0.2)
    }

    private func attach(_ app: NSRunningApplication, _ kind: OfficeKind) {
        let pid = app.processIdentifier
        detach(pid)
        var w = Watched(kind: kind, client: AEClient(pid: pid))
        w.observer = installAX(pid)
        apps[pid] = w
        updateTimer()
        // 应用刚启动时还不响应 Apple Event，多查几次
        for delay in [0.5, 2.0, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.check() } }
    }

    private func detach(_ pid: pid_t) {
        if let obs = apps[pid]?.observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        apps[pid] = nil
        updateTimer()
    }

    private func updateTimer() {
        let needsPolling = apps.values.contains { $0.observer == nil }
        if needsPolling, timer == nil {
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.check() }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !needsPolling {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: 辅助功能事件

    private func installAX(_ pid: pid_t) -> AXObserver? {
        guard AXIsProcessTrusted() else { return nil }
        var obs: AXObserver?
        let cb: AXObserverCallback = { observer, element, note, refcon in
            guard let refcon else { return }
            let me = Unmanaged<OfficeWatcher>.fromOpaque(refcon).takeUnretainedValue()
            if (note as String) == kAXWindowCreatedNotification {
                // 新窗口也订阅关闭事件
                AXObserverAddNotification(observer, element, kAXUIElementDestroyedNotification as CFString, refcon)
            }
            me.scheduleCheck(after: 0.3)
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else { return nil }
        let app = AXUIElementCreateApplication(pid)
        let ref = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(obs, app, n as CFString, ref)
        }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
           let windows = value as? [AXUIElement] {
            for w in windows { AXObserverAddNotification(obs, w, kAXUIElementDestroyedNotification as CFString, ref) }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        return obs
    }

    // MARK: 查询

    func scheduleCheck(after delay: TimeInterval) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.check() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    func check() {
        let snapshot = apps.map { ($0.key, $0.value.kind, $0.value.client) }
        guard !snapshot.isEmpty else { publish(); return }
        queue.async { [weak self] in
            let results = snapshot.map { pid, kind, client in (pid, client.count(kind.documentClass)) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for (pid, n) in results {
                    // 查询失败（应用忙或刚启动）时保留上次的值，不当作 0
                    if let n { self.apps[pid]?.count = n }
                }
                self.publish()
            }
        }
    }

    private func publish() {
        let new: Int?
        if apps.isEmpty {
            new = nil
        } else {
            let known = apps.values.compactMap(\.count)
            let sum = known.reduce(0, +)
            // 还有应用没回过话、且已知的都是 0 时先不报：刚启动时报 0 会让工具栏误以为文档全关了而退出
            if known.count < apps.count && sum == 0 { return }
            new = sum
        }
        let changed = new != total
        total = new
        if changed { onChange?(new) }
        onCheck?(new)
    }
}
