import AppKit
import CoreText

/// 字体目录：系统字体 + Office 自带字体（宋体、仿宋、微软雅黑、Calibri 等）。
///
/// 为了省内存、不卡顿，所有需要打开字体文件的工作都在一个临时子进程（`--build-font-cache`）里做：
/// - 判断每个字体是不是中文字体、取中文名；
/// - 把每个字体的名字用它自己的字形渲染成一张小图（字体预览）。
/// 结果写进缓存目录，子进程退出后字体占的内存随之释放。
/// 工具栏只读这两个文件：一个几十 KB 的列表，一张按需解码的预览图集，不加载任何字体。
/// 缓存按字体目录修改时间和 Office 版本失效，装了新字体会自动重建。
final class FontCatalog {
    struct Entry: Codable {
        let family: String        // 传给 Office 的字体族名
        let display: String       // 列表里显示的名字（中文字体用中文名）
        let isCJK: Bool
        let previewName: String   // PostScript 名（备用）
    }

    static let shared = FontCatalog()

    private(set) var entries: [Entry] = []
    private(set) var isReady = false
    private var byFamily: [String: Int] = [:]
    private var waiters: [() -> Void] = []
    private var loading = false

    /// 预览图：每个字体一行，行高 26 点，2x 分辨率，灰度（白 = 文字）。
    /// 每 32 个字体存成一个小 PNG，滚到哪块才解码哪块，单块解码后约 0.7MB。
    static let previewRowHeight: CGFloat = 26
    static let previewWidth: CGFloat = 220
    static let chunkSize = 32
    private var chunks: [Int: CGImage] = [:]

    // MARK: 读取（主线程调用，后台完成）

    func load(_ done: (() -> Void)? = nil) {
        if isReady { done?(); return }
        if let done { waiters.append(done) }
        guard !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async {
            let list = Self.loadCached() ?? []
            DispatchQueue.main.async {
                self.entries = list
                self.byFamily = Dictionary(list.enumerated().map { ($1.family, $0) }, uniquingKeysWith: { a, _ in a })
                self.isReady = true
                self.loading = false
                let w = self.waiters
                self.waiters.removeAll()
                w.forEach { $0() }
            }
        }
    }

    /// 字体下拉关闭后释放预览图，下次打开再从文件解码（每块约 1ms）。
    func releasePreviews() {
        chunks.removeAll()
    }

    /// 第 i 个字体的预览图（从对应的小图里裁出来，不加载字体）。
    func preview(at i: Int) -> CGImage? {
        guard i >= 0, i < entries.count else { return nil }
        let c = i / Self.chunkSize
        let img: CGImage
        if let cached = chunks[c] {
            img = cached
        } else {
            guard let src = CGImageSourceCreateWithURL(Self.chunkURL(c) as CFURL, nil),
                  let decoded = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            else { return nil }
            chunks[c] = decoded
            img = decoded
        }
        let scale = CGFloat(img.width) / Self.previewWidth
        let h = (Self.previewRowHeight * scale).rounded()
        return img.cropping(to: CGRect(x: 0, y: CGFloat(i % Self.chunkSize) * h, width: CGFloat(img.width), height: h))
    }

    func index(of family: String) -> Int? { byFamily[family] }

    /// Office 返回的字体名可能是中文（宋体）、英文（SimSun）或主题字体（+中文正文 ()），统一转成显示名。
    func displayName(for officeName: String) -> String {
        let n = officeName.replacingOccurrences(of: " ()", with: "").trimmingCharacters(in: .whitespaces)
        if n.hasPrefix("+") { return String(n.dropFirst()) }
        if let i = byFamily[n] { return entries[i].display }
        return n
    }

    func entry(matching officeName: String) -> Entry? {
        let n = officeName.replacingOccurrences(of: " ()", with: "")
        if let i = byFamily[n] { return entries[i] }
        return entries.first { $0.display == n }
    }

    // MARK: 缓存文件

    private struct CacheFile: Codable {
        let fingerprint: String
        let entries: [Entry]
    }

    static var listURL: URL { InstanceLock.directory.appendingPathComponent("fonts.json") }
    static var previewDir: URL { InstanceLock.directory.appendingPathComponent("font-previews", isDirectory: true) }
    static func chunkURL(_ c: Int) -> URL { previewDir.appendingPathComponent("\(c).png") }

    private static let officeFontDir = URL(fileURLWithPath: "/Applications/Microsoft Word.app/Contents/Resources/DFonts")

    static func fingerprint() -> String {
        let fm = FileManager.default
        let dirs = ["/System/Library/Fonts", "/Library/Fonts", fm.homeDirectoryForCurrentUser.path + "/Library/Fonts", officeFontDir.path]
        var parts = dirs.map { path -> String in
            let t = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return String(Int(t))
        }
        parts.append((NSDictionary(contentsOfFile: "/Applications/Microsoft Word.app/Contents/Info.plist")?["CFBundleVersion"] as? String) ?? "")
        parts.append("v4")       // 缓存格式版本
        return parts.joined(separator: "|")
    }

    private static func loadCached() -> [Entry]? {
        let fp = fingerprint()
        if let list = readList(fp) { return list }
        guard let exe = Bundle.main.executablePath else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--build-font-cache"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.qualityOfService = .utility
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        return readList(fp)
    }

    private static func readList(_ fp: String) -> [Entry]? {
        guard let data = try? Data(contentsOf: listURL),
              let cache = try? JSONDecoder().decode(CacheFile.self, from: data),
              cache.fingerprint == fp, !cache.entries.isEmpty,
              FileManager.default.fileExists(atPath: chunkURL(0).path) else { return nil }
        return cache.entries
    }

    // MARK: 构建（只在子进程里运行）

    static func buildCacheFile() {
        let entries = build()
        try? FileManager.default.createDirectory(at: InstanceLock.directory, withIntermediateDirectories: true)
        renderAtlas(entries)
        let cache = CacheFile(fingerprint: fingerprint(), entries: entries.map(\.0))
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: listURL, options: .atomic) }
    }

    private static func build() -> [(Entry, CTFont)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: officeFontDir, includingPropertiesForKeys: nil))?
            .filter { ["ttf", "ttc", "otf"].contains($0.pathExtension.lowercased()) } ?? []
        if !urls.isEmpty { CTFontManagerRegisterFontURLs(urls as CFArray, .process, false, nil) }

        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        let descs = (CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor]) ?? []
        var pick: [String: CTFontDescriptor] = [:]
        for d in descs {
            guard let fam = CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute) as? String,
                  !fam.hasPrefix("."), !fam.hasPrefix("#") else { continue }
            if let old = pick[fam] {
                let style = (CTFontDescriptorCopyAttribute(d, kCTFontStyleNameAttribute) as? String) ?? ""
                let oldStyle = (CTFontDescriptorCopyAttribute(old, kCTFontStyleNameAttribute) as? String) ?? ""
                if isRegular(style) && !isRegular(oldStyle) { pick[fam] = d }
            } else {
                pick[fam] = d
            }
        }

        let zh = Locale(identifier: "zh-Hans")
        var out: [(Entry, CTFont)] = []
        for (fam, d) in pick {
            let font = CTFontCreateWithFontDescriptor(d, 14, nil)
            let cjk = supportsCJK(font)
            var display = fam
            if cjk, let loc = localizedFamily(font), loc != fam { display = loc }
            out.append((Entry(family: fam, display: display, isCJK: cjk, previewName: CTFontCopyPostScriptName(font) as String), font))
        }
        // 中文字体在前，按拼音；西文在后，按字母（和 Word 字体列表一致）
        out.sort { a, b in
            if a.0.isCJK != b.0.isCJK { return a.0.isCJK }
            return a.0.display.compare(b.0.display, options: [.caseInsensitive], range: nil, locale: zh) == .orderedAscending
        }
        return out
    }

    /// 每个字体名用自己的字形渲染成一行：黑底白字的灰度图，显示时当遮罩用，按外观染色。
    /// 每 chunkSize 个字体一张图。
    private static func renderAtlas(_ list: [(Entry, CTFont)]) {
        let fm = FileManager.default
        try? fm.removeItem(at: previewDir)
        try? fm.createDirectory(at: previewDir, withIntermediateDirectories: true)
        let scale: CGFloat = 2
        let w = Int(previewWidth * scale), rowH = Int(previewRowHeight * scale)
        var start = 0
        var chunk = 0
        while start < list.count {
            let rows = Array(list[start..<min(start + chunkSize, list.count)])
            renderChunk(rows, width: w, rowHeight: rowH, scale: scale, to: chunkURL(chunk))
            start += chunkSize
            chunk += 1
        }
    }

    private static func renderChunk(_ rows: [(Entry, CTFont)], width w: Int, rowHeight rowH: Int, scale: CGFloat, to url: URL) {
        guard let ctx = CGContext(data: nil, width: w, height: rowH * rows.count, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: rowH * rows.count))
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(gray: 1, alpha: 1)
        let total = CGFloat(rows.count) * previewRowHeight
        for (i, (e, font)) in rows.enumerated() {
            let attr = NSAttributedString(string: e.display, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let asc = CTFontGetAscent(font), desc = CTFontGetDescent(font)
            // 第 0 行在图的最上面；CGContext 原点在左下，所以从顶部往下排
            let rowTop = total - CGFloat(i) * previewRowHeight
            let baseline = rowTop - (previewRowHeight - (asc + desc)) / 2 - asc
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: rowTop - previewRowHeight, width: previewWidth, height: previewRowHeight))
            ctx.textPosition = CGPoint(x: 0, y: baseline)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func isRegular(_ style: String) -> Bool {
        ["regular", "常规体", "roman", "normal", "book", "w3"].contains(style.lowercased())
    }

    private static func supportsCJK(_ font: CTFont) -> Bool {
        var chars: [UniChar] = Array("中文".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        return CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count)
    }

    private static func localizedFamily(_ font: CTFont) -> String? {
        var lang: Unmanaged<CFString>?
        guard let name = CTFontCopyLocalizedName(font, kCTFontFamilyNameKey, &lang) as String? else { return nil }
        let l = (lang?.takeRetainedValue() as String?) ?? ""
        if l.hasPrefix("zh") || name.unicodeScalars.contains(where: { $0.value >= 0x4E00 && $0.value <= 0x9FFF }) { return name }
        return nil
    }
}
