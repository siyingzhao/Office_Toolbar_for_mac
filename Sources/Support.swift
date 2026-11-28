import AppKit

/// 用户设置。工具栏和后台监听进程是同一个可执行文件，共用这一份 UserDefaults。
enum Prefs {
    private static let d = UserDefaults.standard

    /// 工具栏开关（停用后菜单栏图标还在，只是不弹出）。
    static var enabled: Bool {
        get { d.object(forKey: "enabled") as? Bool ?? true }
        set { d.set(newValue, forKey: "enabled") }
    }

    /// 用户在有文档时手动退出了工具栏：监听进程在文档全部关闭或 Word 退出前不再自动拉起它。
    static var suppressed: Bool {
        get { d.bool(forKey: "suppressUntilNoDocs") }
        set { d.set(newValue, forKey: "suppressUntilNoDocs") }
    }

    /// 只在第一次启动时弹辅助功能授权提示，之后自动启动不再打扰。
    static var didPromptAX: Bool {
        get { d.bool(forKey: "didPromptAX") }
        set { d.set(newValue, forKey: "didPromptAX") }
    }
}

/// 最近使用的字体和颜色，显示在下拉面板里。
enum Recents {
    private static let d = UserDefaults.standard

    static var fonts: [String] { d.stringArray(forKey: "recentFonts") ?? [] }

    static func addFont(_ family: String) {
        var list = fonts.filter { $0 != family }
        list.insert(family, at: 0)
        d.set(Array(list.prefix(6)), forKey: "recentFonts")
    }

    static var colors: [NSColor] { (d.stringArray(forKey: "recentColors") ?? []).compactMap(NSColor.init(hex:)) }

    static func addColor(_ c: NSColor) {
        let hex = c.hexString
        var list = (d.stringArray(forKey: "recentColors") ?? []).filter { $0 != hex }
        list.insert(hex, at: 0)
        d.set(Array(list.prefix(10)), forKey: "recentColors")
    }
}

/// 用文件锁保证同一时间只有一个工具栏、一个监听进程；监听进程也靠它判断工具栏是否在运行。
enum InstanceLock {
    private static var held: [String: Int32] = [:]

    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("io.github.siyingzhao.officetoolbar", isDirectory: true)
    }

    private static func open(_ name: String) -> Int32 {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return Darwin.open(directory.appendingPathComponent("\(name).lock").path, O_CREAT | O_RDWR, 0o644)
    }

    /// 拿到锁后一直持有到进程退出。
    static func acquire(_ name: String) -> Bool {
        if held[name] != nil { return true }
        let fd = open(name)
        guard fd >= 0 else { return true }          // 锁文件打不开时不阻止启动
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            held[name] = fd
            return true
        }
        close(fd)
        return false
    }

    /// 别的进程是否持有这把锁。
    static func isHeld(_ name: String) -> Bool {
        let fd = open(name)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            flock(fd, LOCK_UN)
            return false
        }
        return true
    }
}

/// 管理 ~/Library/LaunchAgents 里的后台监听进程（随 Word 文档自动启动工具栏）。
enum AgentInstaller {
    static let label = "io.github.siyingzhao.officetoolbar.agent"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func install(executable: String) throws {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable, "--agent"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],     // 只在崩溃时重启
            "LimitLoadToSessionType": "Aqua",
            "AbandonProcessGroup": true,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plistURL, options: .atomic)
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
        launchctl(["bootstrap", "gui/\(getuid())", plistURL.path])
    }

    static func uninstall() {
        launchctl(["bootout", "gui/\(getuid())/\(label)"])
        try? FileManager.default.removeItem(at: plistURL)
    }

    @discardableResult
    private static func launchctl(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}

extension NSColor {
    var rgb8: (UInt8, UInt8, UInt8) {
        let c = usingColorSpace(.sRGB) ?? self
        func b(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        return (b(c.redComponent), b(c.greenComponent), b(c.blueComponent))
    }

    var hexString: String {
        let (r, g, b) = rgb8
        return String(format: "%02X%02X%02X", r, g, b)
    }

    convenience init?(hex: String) {
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

/// 菜单栏图标：一个带小三角的浮动工具栏，下面是被选中的一行文字。自绘模板图，和其他应用的图标区分开。
enum StatusIcon {
    static let image: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)
            // 工具栏气泡
            let bar = CGPath(roundedRect: CGRect(x: 1, y: 8, width: 16, height: 7.5), cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
            ctx.addPath(bar)
            ctx.move(to: CGPoint(x: 4, y: 8.2))
            ctx.addLine(to: CGPoint(x: 6.2, y: 5.8))
            ctx.addLine(to: CGPoint(x: 8.4, y: 8.2))
            ctx.closePath()
            ctx.fillPath()
            // 气泡里挖出三个按钮
            ctx.setBlendMode(.clear)
            for i in 0..<3 {
                ctx.fill(CGRect(x: 3.5 + CGFloat(i) * 4.2, y: 10.5, width: 2.6, height: 2.6))
            }
            ctx.setBlendMode(.normal)
            // 被选中的文字（实心块）和后面一段普通文字（细线）
            ctx.fill(CGRect(x: 1, y: 1, width: 9, height: 3.6))
            ctx.fill(CGRect(x: 11.2, y: 2, width: 5.8, height: 1.4))
            return true
        }
        img.isTemplate = true
        return img
    }()
}
