import AppKit

/// 下拉面板的选项数据。
enum Palette {
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    // MARK: 字体颜色（和 Word 的字体颜色面板布局一致）

    /// Office 默认主题色，取不到文档主题时使用。顺序：背景1、文字1、背景2、文字2、个性色1–6。
    static let defaultTheme: [NSColor] = [
        rgb(255, 255, 255), rgb(0, 0, 0), rgb(232, 232, 232), rgb(14, 40, 65),
        rgb(21, 96, 130), rgb(233, 113, 50), rgb(25, 107, 36), rgb(15, 158, 213), rgb(160, 43, 147), rgb(78, 167, 46),
    ]

    /// Word 脚本返回的顺序是 深色1、浅色1、深色2、浅色2、个性色1–6，面板显示顺序是 浅色1、深色1、浅色2、深色2、个性色。
    static func themeForDisplay(_ fromWord: [NSColor]) -> [NSColor] {
        guard fromWord.count == 10 else { return defaultTheme }
        return [fromWord[1], fromWord[0], fromWord[3], fromWord[2]] + Array(fromWord[4...])
    }

    static let themeNames = ["背景 1", "文字 1", "背景 2", "文字 2", "个性色 1", "个性色 2", "个性色 3", "个性色 4", "个性色 5", "个性色 6"]

    /// Word 主题色阵列：每列一个主题色，下面 5 档深浅，和 Word 的算法一致：
    /// 普通颜色依次为 淡色 80%、60%、40%，深色 25%、50%；很深或很浅的颜色规则不同。
    static func shades(of c: NSColor) -> [(NSColor, String)] {
        let s = c.usingColorSpace(.sRGB) ?? c
        let lum = 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent
        if lum < 0.02 {
            return [(tint(s, 0.5), "淡色 50%"), (tint(s, 0.35), "淡色 35%"), (tint(s, 0.25), "淡色 25%"),
                    (tint(s, 0.15), "淡色 15%"), (tint(s, 0.05), "淡色 5%")]
        }
        if lum > 0.98 {
            return [(shade(s, 0.05), "深色 5%"), (shade(s, 0.15), "深色 15%"), (shade(s, 0.25), "深色 25%"),
                    (shade(s, 0.35), "深色 35%"), (shade(s, 0.5), "深色 50%")]
        }
        if lum > 0.8 {
            return [(shade(s, 0.1), "深色 10%"), (shade(s, 0.25), "深色 25%"), (shade(s, 0.5), "深色 50%"),
                    (shade(s, 0.75), "深色 75%"), (shade(s, 0.9), "深色 90%")]
        }
        if lum < 0.2 {
            return [(tint(s, 0.9), "淡色 90%"), (tint(s, 0.75), "淡色 75%"), (tint(s, 0.5), "淡色 50%"),
                    (tint(s, 0.25), "淡色 25%"), (tint(s, 0.1), "淡色 10%")]
        }
        return [(tint(s, 0.8), "淡色 80%"), (tint(s, 0.6), "淡色 60%"), (tint(s, 0.4), "淡色 40%"),
                (shade(s, 0.25), "深色 25%"), (shade(s, 0.5), "深色 50%")]
    }

    private static func tint(_ c: NSColor, _ t: CGFloat) -> NSColor {
        NSColor(srgbRed: c.redComponent + (1 - c.redComponent) * t, green: c.greenComponent + (1 - c.greenComponent) * t,
                blue: c.blueComponent + (1 - c.blueComponent) * t, alpha: 1)
    }

    private static func shade(_ c: NSColor, _ t: CGFloat) -> NSColor {
        NSColor(srgbRed: c.redComponent * (1 - t), green: c.greenComponent * (1 - t), blue: c.blueComponent * (1 - t), alpha: 1)
    }

    /// Word 的「标准色」一行。
    static let standardColors: [(NSColor, String)] = [
        (rgb(192, 0, 0), "深红"), (rgb(255, 0, 0), "红色"), (rgb(255, 192, 0), "橙色"), (rgb(255, 255, 0), "黄色"),
        (rgb(146, 208, 80), "浅绿"), (rgb(0, 176, 80), "绿色"), (rgb(0, 176, 240), "浅蓝"), (rgb(0, 112, 192), "蓝色"),
        (rgb(0, 32, 96), "深蓝"), (rgb(112, 48, 160), "紫色"),
    ]

    // MARK: 突出显示（Word 只支持这 15 种）

    /// 顺序和 WordScript.whighlight 的列表一一对应，排成 5 列 × 3 行，和 Word 的突出显示面板一致。
    static let highlights: [(NSColor, String)] = [
        (rgb(255, 255, 0), "黄色"), (rgb(0, 255, 0), "鲜绿"), (rgb(0, 255, 255), "青绿"), (rgb(255, 0, 255), "粉红"), (rgb(0, 0, 255), "蓝色"),
        (rgb(255, 0, 0), "红色"), (rgb(0, 0, 128), "深蓝"), (rgb(0, 128, 128), "青色"), (rgb(0, 128, 0), "绿色"), (rgb(128, 0, 128), "紫罗兰"),
        (rgb(128, 0, 0), "深红"), (rgb(128, 128, 0), "深黄"), (rgb(128, 128, 128), "灰色 50%"), (rgb(192, 192, 192), "灰色 25%"), (rgb(0, 0, 0), "黑色"),
    ]
    static let noHighlightIndex = 16

    // MARK: 字号

    static let chineseSizes: [(String, Double)] = [
        ("初号", 42), ("小初", 36), ("一号", 26), ("小一", 24), ("二号", 22), ("小二", 18),
        ("三号", 16), ("小三", 15), ("四号", 14), ("小四", 12), ("五号", 10.5), ("小五", 9),
        ("六号", 7.5), ("小六", 6.5), ("七号", 5.5), ("八号", 5),
    ]

    static let pointSizes: [Double] = [5, 5.5, 6.5, 7.5, 8, 9, 10, 10.5, 11, 12, 14, 16, 18, 20, 22, 24, 26, 28, 36, 42, 48, 72]

    static func sizeLabel(_ pt: Double?) -> String {
        guard let pt else { return "" }
        if let cn = chineseSizes.first(where: { abs($0.1 - pt) < 0.01 }) { return cn.0 }
        return String(format: "%g", pt)
    }

    // MARK: 样式

    /// 顺序和 WordScript.wstyle 的列表一一对应。preview 用于面板里的样式预览。
    static let styles: [(label: String, preview: (size: CGFloat, weight: NSFont.Weight, italic: Bool, color: NSColor?))] = [
        ("正文", (13, .regular, false, nil)),
        ("标题", (20, .regular, false, nil)),
        ("副标题", (14, .regular, false, rgb(89, 89, 89))),
        ("标题 1", (18, .regular, false, rgb(15, 71, 97))),
        ("标题 2", (16, .regular, false, rgb(15, 71, 97))),
        ("标题 3", (14, .regular, false, rgb(15, 71, 97))),
        ("引用", (13, .regular, true, rgb(64, 64, 64))),
        ("明显引用", (13, .regular, true, rgb(15, 71, 97))),
        ("强调", (13, .regular, true, nil)),
        ("要点", (13, .bold, false, nil)),
        ("列表段落", (13, .regular, false, nil)),
    ]
}
