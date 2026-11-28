import AppKit

/// 支持的 Office 应用。
enum OfficeKind: String, CaseIterable {
    case word, powerpoint, excel

    var bundleID: String {
        switch self {
        case .word: return "com.microsoft.Word"
        case .powerpoint: return "com.microsoft.Powerpoint"
        case .excel: return "com.microsoft.Excel"
        }
    }

    var displayName: String {
        switch self {
        case .word: return "Word"
        case .powerpoint: return "PowerPoint"
        case .excel: return "Excel"
        }
    }

    /// 文档类的四字符码，用于数文档。
    var documentClass: StaticString {
        switch self {
        case .word: return "docu"
        case .powerpoint: return "pptP"
        case .excel: return "X141"
        }
    }

    init?(bundleID: String?) {
        guard let id = bundleID?.lowercased(), let k = OfficeKind.allCases.first(where: { $0.bundleID.lowercased() == id }) else { return nil }
        self = k
    }

    /// Excel 里单击只是移动活动单元格，太频繁，所以和 Word 一样只在拖选多个单元格或双击时弹出。
    var showsOnSingleClick: Bool { false }

    /// 各应用支持的按钮。
    var capabilities: Set<Capability> {
        switch self {
        case .word: return [.style, .highlight, .painter, .comment, .lists, .align, .clear, .halfPointSizes]
        case .powerpoint: return [.lists, .align, .halfPointSizes]
        case .excel: return [.fill, .align, .merge, .clear]
        }
    }
}

/// 当前选区的格式。混合格式时对应字段为 nil 或空。
struct SelectionState: Equatable {
    /// 选区标识，用来判断选区有没有变（Word 是字符位置，PowerPoint 是偏移+长度，Excel 是首行列+单元格数）。
    var key: [Int] = []
    var hasSelection = false
    var bold: Bool?
    var italic: Bool?
    var underline: Bool?
    var eastAsianFont = ""
    var latinFont = ""
    var fontSize: Double?
    var styleName = ""
    var alignment: Alignment?
    var merged: Bool?
}

enum Alignment: CaseIterable { case left, center, right }

/// 工具栏发出的命令，和具体应用无关，由各应用的适配器翻译成 Apple Event。
enum FormatAction {
    case bold(Bool), italic(Bool), underline(Bool)
    case growFont, shrinkFont
    case fontSize(Double)
    case font(String)               // 中文字体：中西文一起改
    case latinFont(String)          // 西文字体：只改西文
    case eastAsianFont(String)      // 只改中文，用于主题字体
    case color(NSColor)
    case autoColor
    case highlight(Int)             // Word：1...15 对应 Palette.highlights，16 = 无
    case fill(NSColor?)             // Excel 单元格填充，nil = 无填充
    case style(Int)                 // Word：1... 对应 Palette.styles
    case align(Alignment)
    case bullets, numbering
    case mergeToggle
    case clearFormatting
    case copyFormat, pasteFormat
    case insertComment
}

/// 每个应用一个适配器。所有方法都在后台串行队列上调用，不碰界面。
protocol OfficeAdapter {
    var kind: OfficeKind { get }
    var client: AEClient { get }
    func readState() -> SelectionState?
    /// 只读选区标识，比 readState 更便宜，用于判断选区是否变化。
    func readKey() -> [Int]?
    func perform(_ action: FormatAction)
    func themeColors() -> [NSColor]?
    /// 该应用支持哪些按钮。
    var capabilities: Set<Capability> { get }
}

enum Capability: Hashable {
    case style, highlight, fill, painter, comment, lists, align, merge, clear, halfPointSizes
}

extension OfficeAdapter {
    func documentCount() -> Int? { client.count(kind.documentClass) }
}

enum Adapters {
    static func make(_ kind: OfficeKind, pid: pid_t) -> OfficeAdapter {
        let c = AEClient(pid: pid)
        switch kind {
        case .word: return WordAdapter(client: c)
        case .powerpoint: return PowerPointAdapter(client: c)
        case .excel: return ExcelAdapter(client: c)
        }
    }
}
