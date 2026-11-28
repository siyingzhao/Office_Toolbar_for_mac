import AppKit
import ApplicationServices

// 同一个可执行文件有三种运行模式：
//   默认：               工具栏本体（菜单栏图标 + 浮动工具栏）。Office 文档全部关闭或 Office 都退出时自行退出。
//   --agent：            后台监听，LaunchAgent 登录时启动。不创建任何界面（不初始化 NSApplication，约 3MB），
//                        Word / PowerPoint / Excel 有文档时拉起工具栏。
//   --build-font-cache： 临时子进程，构建字体目录和预览图后退出（见 FontCatalog）。

// MARK: - 后台监听

final class Agent {
    private let watcher = OfficeWatcher()

    func run() -> Never {
        guard InstanceLock.acquire("agent") else { exit(0) }
        watcher.onCheck = { [weak self] n in self?.handle(n) }
        watcher.start()
        RunLoop.main.run()
        exit(0)
    }

    private var lastLaunch = Date.distantPast

    private func handle(_ count: Int?) {
        guard let count, count > 0 else {
            // 没有文档了：解除“用户手动退出”的标记，下次打开文档时照常启动
            Prefs.suppressed = false
            return
        }
        guard !Prefs.suppressed, !InstanceLock.isHeld("toolbar") else { return }
        // 工具栏启动到拿到实例锁之间有一小段时间，别在这期间重复启动
        guard Date().timeIntervalSince(lastLaunch) > 3 else { return }
        lastLaunch = Date()
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = false
        cfg.addsToRecentItems = false
        cfg.createsNewApplicationInstance = true          // 监听进程和工具栏是同一个 bundle
        cfg.arguments = ["--launched-by-agent"]           // 告诉工具栏：启动时已经有文档了
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, err in
            if let err { NSLog("[OfficeToolbar] 启动工具栏失败: %@", err.localizedDescription) }
        }
    }
}

// MARK: - 工具栏本体

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = ToolbarController()
    private let watcher = OfficeWatcher()
    private var statusItem: NSStatusItem!
    // 由监听进程拉起时一定已经有文档；手动打开时要等看到文档后才开始跟随
    private var sawDocument = CommandLine.arguments.contains("--launched-by-agent")
    private var quitting = false

    func applicationDidFinishLaunching(_ note: Notification) {
        guard InstanceLock.acquire("toolbar") else { exit(0) }

        controller.enabled = Prefs.enabled
        controller.onPainterChange = { [weak self] on in self?.updateIcon(painter: on) }
        controller.start()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon(painter: false)

        watcher.onChange = { [weak self] n in self?.documentsChanged(n) }
        watcher.start()

        if !AgentInstaller.isInstalled { installAgent(silent: true) }

        if !AXIsProcessTrusted() && !Prefs.didPromptAX {
            Prefs.didPromptAX = true
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    /// 三个应用的文档都关完后，工具栏彻底退出。
    /// 手动打开但还没有文档时不退出，等出现过文档后才开始跟随。
    private func documentsChanged(_ n: Int?) {
        if let n, n > 0 { sawDocument = true; return }
        if sawDocument { quit(byUser: false) }
    }

    private func quit(byUser: Bool) {
        guard !quitting else { return }
        quitting = true
        if byUser, let n = watcher.total, n > 0 { Prefs.suppressed = true }
        controller.stop()
        NSApp.terminate(nil)
    }

    private func updateIcon(painter: Bool) {
        guard let button = statusItem.button else { return }
        if painter, let img = NSImage(systemSymbolName: "paintbrush.fill", accessibilityDescription: "格式刷") {
            img.isTemplate = true
            button.image = img
        } else {
            button.image = StatusIcon.image
        }
        button.appearsDisabled = !controller.enabled
        button.toolTip = painter ? "格式刷已就绪：拖选目标文字即可应用（Esc 取消）" : "Office 浮动工具栏"
    }

    // MARK: 菜单

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggle = item("启用浮动工具栏", #selector(toggleEnabled))
        toggle.state = controller.enabled ? .on : .off
        menu.addItem(toggle)

        let appearanceItem = NSMenuItem(title: "外观", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for a in ToolbarAppearance.allCases {
            let it = item(a.title, #selector(setAppearance(_:)))
            it.representedObject = a.rawValue
            it.state = ToolbarAppearance.current == a ? .on : .off
            sub.addItem(it)
        }
        appearanceItem.submenu = sub
        menu.addItem(appearanceItem)

        let auto = item("打开 Office 文档时自动启动", #selector(toggleAgent))
        auto.state = AgentInstaller.isInstalled ? .on : .off
        menu.addItem(auto)

        menu.addItem(.separator())
        let ax = AXIsProcessTrusted()
        let axItem = item(ax ? "辅助功能权限：已授权" : "辅助功能权限：未授权（点此打开设置）", ax ? nil : #selector(openAXSettings))
        axItem.isEnabled = !ax
        menu.addItem(axItem)

        menu.addItem(.separator())
        menu.addItem(item("退出", #selector(quitFromMenu), key: "q"))
    }

    private func item(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    @objc private func toggleEnabled() {
        controller.enabled.toggle()
        Prefs.enabled = controller.enabled
        updateIcon(painter: false)
    }

    @objc private func setAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let a = ToolbarAppearance(rawValue: raw) else { return }
        ToolbarAppearance.current = a
    }

    @objc private func toggleAgent() {
        if AgentInstaller.isInstalled { AgentInstaller.uninstall() } else { installAgent(silent: false) }
    }

    private func installAgent(silent: Bool) {
        guard let exe = Bundle.main.executablePath else { return }
        do {
            try AgentInstaller.install(executable: exe)
        } catch where !silent {
            let alert = NSAlert()
            alert.messageText = "设置自动启动失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        } catch {
            NSLog("[OfficeToolbar] 安装后台监听失败: %@", error.localizedDescription)
        }
    }

    @objc private func openAXSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func quitFromMenu() { quit(byUser: true) }
}

// MARK: - 入口

let args = CommandLine.arguments
if args.contains("--build-font-cache") {
    FontCatalog.buildCacheFile()
    exit(0)
}
if args.contains("--agent") {
    Agent().run()
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)          // 不出现在程序坞和 ⌘Tab
let delegate = AppDelegate()
app.delegate = delegate
app.run()
