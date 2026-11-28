import AppKit

/// Word 适配器。四字符码取自 Word.sdef，已在 Word 16.90 上实测。
struct WordAdapter: OfficeAdapter {
    let kind = OfficeKind.word
    let client: AEClient

    var capabilities: Set<Capability> { kind.capabilities }

    private var sel: Spec { Spec.app.prop("sele") }                  // selection
    private var font: Spec { sel.prop("wFnO") }                      // font object of selection
    private var text: Spec { sel.prop("wTxR") }                      // text object of selection
    private var doc: Spec { Spec.app.prop("1003") }                  // active document

    func readKey() -> [Int]? {
        guard let a = client.get(sel.prop("2903"))?.int, let b = client.get(sel.prop("2905"))?.int else { return nil }
        return [a, b]
    }

    func readState() -> SelectionState? {
        guard let key = readKey() else { return nil }
        var s = SelectionState(key: key, hasSelection: key[1] > key[0])
        guard s.hasSelection else { return s }
        s.bold = client.get(font.prop("bold"))?.bool
        s.italic = client.get(font.prop("ital"))?.bool
        if let u = client.get(font.prop("undl"))?.enumCode { s.underline = u != 0x0201_0000 }   // underline none
        s.eastAsianFont = client.get(font.prop("2148"))?.text ?? ""
        s.latinFont = client.get(font.prop("pnam"))?.text ?? ""
        s.fontSize = client.get(font.prop("ptsz"))?.real
        // 段落样式：style of paragraph 1 of text object of selection，返回的是按名字定位的说明符，名字就在里面
        if let st = client.get(text.item("cpar", 1).prop("1695")) {
            s.styleName = st.forKeyword(AEKeyword(keyAEKeyData))?.stringValue ?? ""
        }
        if let a = client.get(text.item("cpar", 1).prop("w136").prop("1918"))?.enumCode {
            s.alignment = Self.alignments.first { $0.value == a }?.key
        }
        return s
    }

    private static let alignments: [Alignment: OSType] = [.left: 0x021e_0000, .center: 0x021e_0001, .right: 0x021e_0002]

    /// WdColorIndex，顺序和 Palette.highlights 一致，最后一个是“无颜色”。
    private static let highlightCodes: [OSType] = [
        0x01fe_0007, 0x01fe_0004, 0x01fe_0003, 0x01fe_0005, 0x01fe_0002,
        0x01fe_0006, 0x01fe_0009, 0x01fe_000a, 0x01fe_000b, 0x01fe_000c,
        0x01fe_000d, 0x01fe_000e, 0x01fe_000f, 0x01fe_0010, 0x01fe_0001,
        0x01fe_0000,
    ]

    /// WdBuiltinStyle，顺序和 Palette.styles 一致。
    private static let styleCodes: [OSType] = [
        0x0247_ffff, 0x0247_ffc1, 0x0247_ffb5, 0x0247_fffe, 0x0247_fffd, 0x0247_fffc,
        0x0247_ff4b, 0x0247_ff4a, 0x0247_ffa7, 0x0247_ffa8, 0x0247_ff4c,
    ]

    func perform(_ action: FormatAction) {
        let c = client
        switch action {
        case .bold(let v): c.set(font.prop("bold"), .init(boolean: v))
        case .italic(let v): c.set(font.prop("ital"), .init(boolean: v))
        case .underline(let v): c.set(font.prop("undl"), .init(enumCode: v ? 0x0201_0001 : 0x0201_0000))
        case .growFont: c.command("sWRD", "2154", font)
        case .shrinkFont: c.command("sWRD", "2155", font)
        case .fontSize(let pt): c.set(font.prop("ptsz"), .init(double: pt))
        case .font(let n): c.set(font.prop("pnam"), .init(string: n))
        case .latinFont(let n):
            c.set(font.prop("2150"), .init(string: n))      // ascii name
            c.set(font.prop("2152"), .init(string: n))      // other name
        case .eastAsianFont(let n): c.set(font.prop("2148"), .init(string: n))
        case .color(let col): c.set(font.prop("colr"), .rgb(col, scale: 65535))
        case .autoColor: c.set(font.prop("2362"), .init(enumCode: 0x01fe_0000))
        case .highlight(let i):
            guard i >= 1, i <= Self.highlightCodes.count else { return }
            c.set(text.prop("1708"), .init(enumCode: Self.highlightCodes[i - 1]))
        case .style(let i):
            guard i >= 1, i <= Self.styleCodes.count else { return }
            c.set(text.prop("1695"), .init(enumCode: Self.styleCodes[i - 1]))
        case .align(let a):
            if let code = Self.alignments[a] { c.set(sel.prop("w136").prop("1918"), .init(enumCode: code)) }
        case .bullets: c.command("sWRD", "1827", text.prop("w123"))
        case .numbering: c.command("sWRD", "wAnD", text.prop("w123"))
        case .clearFormatting: c.command("sWRD", "wClf", sel)
        case .copyFormat: c.command("sWRD", "3024", sel)
        case .pasteFormat: c.command("sWRD", "3025", sel)
        case .insertComment:
            c.create("w158", at: doc, properties: [(fourCC("2349"), .init(string: "")), (fourCC("w122"), text.desc)])
        case .fill, .mergeToggle:
            break
        }
    }

    func themeColors() -> [NSColor]? {
        let scheme = doc.prop("14A0").prop("o101")
        var out: [NSColor] = []
        for i in 1...10 {
            guard let c = client.get(scheme.item("o104", i).prop("3904"))?.rgbColor(scale: 65535) else { return nil }
            out.append(c)
        }
        return out
    }
}
