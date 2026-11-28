// 生成应用图标：深蓝圆角方块，上面一块浮动工具栏（三个按钮），下面一行被高亮选中的文字。
// 用法：swift MakeIcon.swift <输出目录>.iconset
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let u = s / 1024

    // 底板（macOS 图标网格：824 内容区，四周留 100）
    let plate = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 24 * u, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    let platePath = CGPath(roundedRect: plate, cornerWidth: 185 * u, cornerHeight: 185 * u, transform: nil)
    ctx.addPath(platePath)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [NSColor(srgbRed: 0.16, green: 0.40, blue: 0.86, alpha: 1).cgColor,
                                   NSColor(srgbRed: 0.07, green: 0.20, blue: 0.55, alpha: 1).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
    ctx.restoreGState()

    // 被选中的一行文字（黄色高亮）+ 下面两行普通文字
    ctx.setFillColor(NSColor(srgbRed: 1, green: 0.84, blue: 0.2, alpha: 1).cgColor)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 210 * u, y: 330 * u, width: 420 * u, height: 92 * u), cornerWidth: 14 * u, cornerHeight: 14 * u, transform: nil))
    ctx.fillPath()
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.55).cgColor)
    for (x, y, w) in [(650.0, 352.0, 164.0), (210.0, 234.0, 604.0)] {
        ctx.addPath(CGPath(roundedRect: CGRect(x: x * u, y: y * u, width: w * u, height: 46 * u), cornerWidth: 23 * u, cornerHeight: 23 * u, transform: nil))
        ctx.fillPath()
    }
    ctx.setFillColor(NSColor(srgbRed: 0.07, green: 0.20, blue: 0.55, alpha: 1).cgColor)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 236 * u, y: 356 * u, width: 368 * u, height: 40 * u), cornerWidth: 20 * u, cornerHeight: 20 * u, transform: nil))
    ctx.fillPath()

    // 浮动工具栏气泡
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * u), blur: 30 * u, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    let bar = CGMutablePath()
    bar.addRoundedRect(in: CGRect(x: 250 * u, y: 520 * u, width: 560 * u, height: 220 * u), cornerWidth: 52 * u, cornerHeight: 52 * u)
    bar.move(to: CGPoint(x: 330 * u, y: 524 * u))
    bar.addLine(to: CGPoint(x: 372 * u, y: 452 * u))
    bar.addLine(to: CGPoint(x: 432 * u, y: 524 * u))
    bar.closeSubpath()
    ctx.addPath(bar)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // 工具栏上的三个按钮：B、颜色条、下划线
    let ink = NSColor(srgbRed: 0.10, green: 0.22, blue: 0.52, alpha: 1)
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let bFont = NSFont.systemFont(ofSize: 150 * u, weight: .heavy)
    ("B" as NSString).draw(in: CGRect(x: 280 * u, y: 540 * u, width: 150 * u, height: 180 * u),
                           withAttributes: [.font: bFont, .foregroundColor: ink, .paragraphStyle: para])
    ctx.setFillColor(NSColor(srgbRed: 0.88, green: 0.20, blue: 0.20, alpha: 1).cgColor)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 470 * u, y: 572 * u, width: 120 * u, height: 116 * u), cornerWidth: 26 * u, cornerHeight: 26 * u, transform: nil))
    ctx.fillPath()
    ctx.setFillColor(ink.cgColor)
    ctx.fill(CGRect(x: 640 * u, y: 572 * u, width: 120 * u, height: 22 * u))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 650 * u, y: 614 * u, width: 100 * u, height: 82 * u), cornerWidth: 12 * u, cornerHeight: 12 * u, transform: nil))
    ctx.setLineWidth(20 * u)
    ctx.setStrokeColor(ink.cgColor)
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! draw(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
print("ok")
