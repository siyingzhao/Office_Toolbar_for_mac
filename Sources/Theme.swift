import AppKit

/// 工具栏外观。默认浅色，不跟随系统深色模式；可以在菜单栏里切换。
enum ToolbarAppearance: String, CaseIterable {
    case light, dark, system

    static let key = "appearance"

    static var current: ToolbarAppearance {
        get { ToolbarAppearance(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .light }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            NotificationCenter.default.post(name: .toolbarAppearanceChanged, object: nil)
        }
    }

    var title: String {
        switch self {
        case .light: return "浅色"
        case .dark: return "深色"
        case .system: return "跟随系统"
        }
    }

    /// nil 表示跟随系统。
    var nsAppearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        }
    }
}

extension Notification.Name {
    static let toolbarAppearanceChanged = Notification.Name("toolbarAppearanceChanged")
}
