import AppKit

/// PowerPoint 适配器：作用于文本框里选中的文字。四字符码取自 PowerPoint.sdef，已在 16.90 上实测。
struct PowerPointAdapter: OfficeAdapter {
    let kind = OfficeKind.powerpoint
    let client: AEClient

    var capabilities: Set<Capability> { kind.capabilities }

    private var sel: Spec { Spec.app.prop("AAWn").prop("SelO") }     // selection of active window
    private var text: Spec { sel.prop("TObj") }                      // text range of selection
    private var font: Spec { text.prop("PpFc") }
    private var para: Spec { text.prop("PpFT") }

    private static let textSelection: OSType = 0x00ce_0003

    func readKey() -> [Int]? {
        guard client.get(sel.prop("pSTy"))?.enumCode == Self.textSelection,
              let off = client.get(text.prop("TRst"))?.int, let len = client.get(text.prop("TRln"))?.int else { return nil }
        return [off, len]
    }

    func readState() -> SelectionState? {
        guard let key = readKey() else { return nil }
        // 只有插入点时 PowerPoint 也报告长度 1，用内容判断是否真的选中了文字
        let content = client.get(text.prop("pTdT"))?.text ?? ""
        var s = SelectionState(key: key, hasSelection: key[1] > 1 || (key[1] == 1 && !content.isEmpty && content != "\r"))
        guard s.hasSelection else { return s }
        s.bold = client.get(font.prop("bold"))?.bool
        s.italic = client.get(font.prop("ital"))?.bool
        s.underline = client.get(font.prop("undl"))?.bool
        s.eastAsianFont = client.get(font.prop("FEnm"))?.text ?? ""
        s.latinFont = client.get(font.prop("fNMe"))?.text ?? ""
        s.fontSize = client.get(font.prop("Fsze"))?.real
        if let a = client.get(para.prop("PFag"))?.enumCode {
            s.alignment = Self.alignments.first { $0.value == a }?.key
        }
        return s
    }

    private static let alignments: [Alignment: OSType] = [.left: 0x00e7_0001, .center: 0x00e7_0002, .right: 0x00e7_0003]
    private static let bulletNone: OSType = 0x00e8_0000
    private static let bulletDot: OSType = 0x00e8_0001
    private static let bulletNumber: OSType = 0x00e8_0002

    func perform(_ action: FormatAction) {
        let c = client
        switch action {
        case .bold(let v): c.set(font.prop("bold"), .init(boolean: v))
        case .italic(let v): c.set(font.prop("ital"), .init(boolean: v))
        case .underline(let v): c.set(font.prop("undl"), .init(boolean: v))
        case .growFont, .shrinkFont:
            // PowerPoint 没有 grow/shrink 命令，按 Word 的字号档位走一档
            guard let cur = c.get(font.prop("Fsze"))?.real else { return }
            let up: Bool = { if case .growFont = action { return true } else { return false } }()
            c.set(font.prop("Fsze"), .init(double: FontSteps.next(from: cur, up: up)))
        case .fontSize(let pt): c.set(font.prop("Fsze"), .init(double: pt))
        case .font(let n):
            c.set(font.prop("FEnm"), .init(string: n))
            c.set(font.prop("fNMe"), .init(string: n))
        case .latinFont(let n): c.set(font.prop("fNMe"), .init(string: n))
        case .eastAsianFont(let n): c.set(font.prop("FEnm"), .init(string: n))
        case .color(let col): c.set(font.prop("Fclr"), .rgb(col, scale: 255))
        case .autoColor: c.set(font.prop("FCTI"), .init(enumCode: 0x00c2_000d))   // 文字 1
        case .align(let a):
            if let code = Self.alignments[a] { c.set(para.prop("PFag"), .init(enumCode: code)) }
        case .bullets, .numbering:
            // 和 Word 一样：已经是这种列表就取消，否则应用
            let want: OSType = { if case .bullets = action { return Self.bulletDot } else { return Self.bulletNumber } }()
            let bt = para.prop("PBtF").prop("BLty")
            let cur = c.get(bt)?.enumCode
            c.set(bt, .init(enumCode: cur == want ? Self.bulletNone : want))
        case .highlight, .fill, .style, .mergeToggle, .clearFormatting, .copyFormat, .pasteFormat, .insertComment:
            break
        }
    }

    func themeColors() -> [NSColor]? {
        let scheme = Spec.app.prop("AAPr").prop("SlMr").prop("pThm").prop("DTcS")
        var out: [NSColor] = []
        for i in 1...10 {
            guard let c = client.get(scheme.item("DThC", i).prop("tRGB"))?.rgbColor(scale: 255) else { return nil }
            out.append(c)
        }
        return out
    }
}

/// Word 的增大/减小字号档位，PowerPoint 和 Excel 用它模拟 grow font / shrink font。
enum FontSteps {
    static let steps: [Double] = [8, 9, 10, 10.5, 11, 12, 14, 16, 18, 20, 22, 24, 26, 28, 36, 48, 72]

    static func next(from cur: Double, up: Bool, integerOnly: Bool = false) -> Double {
        let list = integerOnly ? steps.filter { $0 == $0.rounded() } : steps
        if up {
            if let n = list.first(where: { $0 > cur + 0.01 }) { return n }
            return min(cur + 10, 409)
        } else {
            if let n = list.last(where: { $0 < cur - 0.01 }) { return n }
            return max(cur - 1, 1)
        }
    }
}
