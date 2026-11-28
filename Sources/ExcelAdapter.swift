import AppKit

/// Excel 适配器：作用于选中的单元格。四字符码取自 Excel.sdef，已在 16.90 上实测。
/// 注意 Excel 的脚本接口字号只接受整数（设 10.5 会变成 10），所以不提供半磅字号。
struct ExcelAdapter: OfficeAdapter {
    let kind = OfficeKind.excel
    let client: AEClient

    var capabilities: Set<Capability> { kind.capabilities }

    private var sel: Spec { Spec.app.prop("sele") }
    private var font: Spec { sel.prop("XftO") }
    private var interior: Spec { sel.prop("XitO") }

    /// 选区标识：首行、首列，加地址字符串（$A$1:$C$3）的稳定哈希（FNV-1a）。
    /// 不用 String.hashValue，它每次启动随机化。
    func readKey() -> [Int]? {
        guard let addr = client.send(fourCC("sTBL"), fourCC("1515"), sel.desc)?.text,
              let row = client.get(sel.prop("XfrX"))?.int, let col = client.get(sel.prop("XfcX"))?.int else { return nil }
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in addr.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return [row, col, Int(truncatingIfNeeded: h)]
    }

    func readState() -> SelectionState? {
        guard let key = readKey() else { return nil }
        var s = SelectionState(key: key, hasSelection: true)
        s.bold = client.get(font.prop("bold"))?.bool
        s.italic = client.get(font.prop("ital"))?.bool
        if let u = client.get(font.prop("undl"))?.enumCode { s.underline = u != Self.underlineNone }
        let name = client.get(font.prop("pnam"))?.text ?? ""
        s.eastAsianFont = name
        s.latinFont = name
        if let sz = client.get(font.prop("ptsz"))?.real, sz > 0 { s.fontSize = sz }
        if let a = client.get(sel.prop("1575"))?.enumCode {
            s.alignment = Self.alignments.first { $0.value == a }?.key
        }
        s.merged = client.get(sel.prop("1588"))?.bool
        return s
    }

    private static let underlineNone: OSType = 0x0211_efd2
    private static let underlineSingle: OSType = 0x0212_0002
    private static let alignments: [Alignment: OSType] = [.left: 0x0208_efdd, .center: 0x0208_eff4, .right: 0x0208_efc8]

    func perform(_ action: FormatAction) {
        let c = client
        switch action {
        case .bold(let v): c.set(font.prop("bold"), .init(boolean: v))
        case .italic(let v): c.set(font.prop("ital"), .init(boolean: v))
        case .underline(let v): c.set(font.prop("undl"), .init(enumCode: v ? Self.underlineSingle : Self.underlineNone))
        case .growFont, .shrinkFont:
            guard let cur = c.get(font.prop("ptsz"))?.real, cur > 0 else { return }
            let up: Bool = { if case .growFont = action { return true } else { return false } }()
            c.set(font.prop("ptsz"), .init(int32: Int32(FontSteps.next(from: cur, up: up, integerOnly: true))))
        case .fontSize(let pt): c.set(font.prop("ptsz"), .init(int32: Int32(pt.rounded())))
        case .font(let n), .latinFont(let n), .eastAsianFont(let n):
            guard !n.hasPrefix("+") else { return }          // Excel 没有“+中文正文”这类主题字体写法
            c.set(font.prop("pnam"), .init(string: n))
        case .color(let col): c.set(font.prop("colr"), .rgb(col, scale: 255))
        case .autoColor: c.set(font.prop("XfcI"), .init(enumCode: 0x01f6_eff7))
        case .fill(let col):
            if let col { c.set(interior.prop("colr"), .rgb(col, scale: 255)) }
            else { c.set(interior.prop("1098"), .init(enumCode: 0x01f6_efd2)) }
        case .align(let a):
            if let code = Self.alignments[a] { c.set(sel.prop("1575"), .init(enumCode: code)) }
        case .mergeToggle:
            if c.get(sel.prop("1588"))?.bool == true {
                c.command("sTBL", "1586", sel)
            } else {
                // 选区里有多个值时 Excel 会弹确认框，等用户点完才返回，所以给足时间
                c.command("sTBL", "1585", sel, timeout: 120)
            }
        case .clearFormatting: c.command("sCRT", "1532", sel)
        case .highlight, .style, .bullets, .numbering, .copyFormat, .pasteFormat, .insertComment:
            break
        }
    }

    func themeColors() -> [NSColor]? {
        let scheme = Spec.app.prop("1172").prop("pThm").prop("DTcS")
        var out: [NSColor] = []
        for i in 1...10 {
            guard let c = client.get(scheme.item("DThC", i).prop("tRGB"))?.rgbColor(scale: 255) else { return nil }
            out.append(c)
        }
        return out
    }
}
