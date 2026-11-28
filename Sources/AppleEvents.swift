import AppKit
import Carbon

/// 直接收发 Apple Event 的轻量封装，不经过 AppleScript。
///
/// 和 NSAppleScript 相比：
/// - 每次读写 0.3–0.9ms（AppleScript 3–15ms，第一次 100ms 以上）；
/// - 可以在任意线程调用，不占主线程；
/// - 不用加载 Office 将近 1MB 的脚本字典，省内存。
/// 用 pid 定位目标应用，应用没运行时不会把它拉起来。

@inline(__always) func fourCC(_ s: StaticString) -> OSType {
    s.withUTF8Buffer { $0.reduce(0) { ($0 << 8) | OSType($1) } }
}

/// 对象说明符，对应 AppleScript 的 `bold of font object of selection` 这种写法。
struct Spec {
    let desc: NSAppleEventDescriptor

    static let app = Spec(desc: .null())

    func prop(_ code: StaticString) -> Spec {
        element(OSType(typeProperty), form: OSType(formPropertyID), key: NSAppleEventDescriptor(typeCode: fourCC(code)))
    }

    func item(_ cls: StaticString, _ index: Int) -> Spec {
        element(fourCC(cls), form: OSType(formAbsolutePosition), key: NSAppleEventDescriptor(int32: Int32(index)))
    }

    private func element(_ want: OSType, form: OSType, key: NSAppleEventDescriptor) -> Spec {
        let r = NSAppleEventDescriptor.record()
        r.setDescriptor(NSAppleEventDescriptor(typeCode: want), forKeyword: AEKeyword(keyAEDesiredClass))
        r.setDescriptor(NSAppleEventDescriptor(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        r.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        r.setDescriptor(desc, forKeyword: AEKeyword(keyAEContainer))
        return Spec(desc: r.coerce(toDescriptorType: OSType(typeObjectSpecifier)) ?? r)
    }
}

/// 发往某个 Office 应用的事件通道。
struct AEClient {
    let pid: pid_t
    private let target: NSAppleEventDescriptor

    init(pid: pid_t) {
        self.pid = pid
        target = NSAppleEventDescriptor(processIdentifier: pid)
    }

    /// 发送一个事件，返回 direct 参数。应用报错或超时返回 nil。
    @discardableResult
    func send(_ cls: OSType, _ id: OSType, _ direct: NSAppleEventDescriptor?,
              _ params: [(OSType, NSAppleEventDescriptor)] = [], timeout: TimeInterval = 2) -> NSAppleEventDescriptor? {
        let ev = NSAppleEventDescriptor(eventClass: cls, eventID: id, targetDescriptor: target,
                                        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let direct { ev.setParam(direct, forKeyword: keyDirectObject) }
        for (k, v) in params { ev.setParam(v, forKeyword: k) }
        guard let reply = try? ev.sendEvent(options: [.waitForReply], timeout: timeout) else { return nil }
        if let e = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), e.int32Value != 0 { return nil }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }

    func get(_ s: Spec) -> NSAppleEventDescriptor? {
        send(fourCC("core"), fourCC("getd"), s.desc)
    }

    func set(_ s: Spec, _ v: NSAppleEventDescriptor) {
        send(fourCC("core"), fourCC("setd"), s.desc, [(fourCC("data"), v)])
    }

    /// 对 direct 对象执行一个应用自定义命令，如 Word 的 grow font（'sWRD'/'2154'）。
    func command(_ cls: StaticString, _ id: StaticString, _ direct: Spec, timeout: TimeInterval = 2) {
        send(fourCC(cls), fourCC(id), direct.desc, timeout: timeout)
    }

    /// 应用的某类元素数量，如文档数。
    func count(_ cls: StaticString) -> Int? {
        send(fourCC("core"), fourCC("cnte"), .null(), [(fourCC("kocl"), NSAppleEventDescriptor(typeCode: fourCC(cls)))])
            .map { Int($0.int32Value) }
    }

    func create(_ cls: StaticString, at container: Spec, properties: [(OSType, NSAppleEventDescriptor)]) {
        let rec = NSAppleEventDescriptor.record()
        for (k, v) in properties { rec.setDescriptor(v, forKeyword: k) }
        send(fourCC("core"), fourCC("crel"), nil, [(fourCC("kocl"), NSAppleEventDescriptor(typeCode: fourCC(cls))),
                                                  (fourCC("insh"), container.desc), (fourCC("prdt"), rec)])
    }
}

// MARK: - 描述符取值

extension NSAppleEventDescriptor {
    /// 应用返回的 missing value（混合格式时常见）或空值。
    var isMissing: Bool {
        if descriptorType == typeNull { return true }
        let isTypeLike = descriptorType == typeType || descriptorType == OSType(typeEnumerated)
        return isTypeLike && typeCodeValue == OSType(cMissingValue)
    }

    var int: Int? {
        isMissing ? nil : coerce(toDescriptorType: typeSInt32).map { Int($0.int32Value) }
    }

    var real: Double? {
        isMissing ? nil : coerce(toDescriptorType: typeIEEE64BitFloatingPoint)?.doubleValue
    }

    var bool: Bool? {
        isMissing ? nil : coerce(toDescriptorType: typeBoolean)?.booleanValue
    }

    var text: String? {
        isMissing ? nil : stringValue
    }

    /// 枚举值的四字符码。
    var enumCode: OSType? {
        isMissing ? nil : enumCodeValue
    }

    /// {r, g, b} 列表转颜色。scale 是分量最大值：Word 用 65535，PowerPoint、Excel 用 255。
    func rgbColor(scale: Double) -> NSColor? {
        guard numberOfItems == 3,
              let r = atIndex(1)?.int, let g = atIndex(2)?.int, let b = atIndex(3)?.int else { return nil }
        return NSColor(srgbRed: CGFloat(Double(r) / scale), green: CGFloat(Double(g) / scale),
                       blue: CGFloat(Double(b) / scale), alpha: 1)
    }

    static func rgb(_ c: NSColor, scale: Double) -> NSAppleEventDescriptor {
        let s = c.usingColorSpace(.sRGB) ?? c
        let l = NSAppleEventDescriptor.list()
        for (i, v) in [s.redComponent, s.greenComponent, s.blueComponent].enumerated() {
            l.insert(NSAppleEventDescriptor(int32: Int32((Double(v) * scale).rounded())), at: i + 1)
        }
        return l
    }
}
