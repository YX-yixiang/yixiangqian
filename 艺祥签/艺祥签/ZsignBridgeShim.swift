import Foundation
import Compression
import ZsignSigner

// 本机解压 / 打包：不依赖 zsign 的 C++ 静态库，直接读写标准 ZIP。
// 这样从软件源导入 IPA 时一定能读出真实名称、版本、Bundle ID 和包内插件。

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        let a = self[index(startIndex, offsetBy: offset)]
        let b = self[index(startIndex, offsetBy: offset + 1)]
        return UInt16(a) | (UInt16(b) << 8)
    }
    func u32(_ offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        let a = self[index(startIndex, offsetBy: offset)]
        let b = self[index(startIndex, offsetBy: offset + 1)]
        let c = self[index(startIndex, offsetBy: offset + 2)]
        let d = self[index(startIndex, offsetBy: offset + 3)]
        return UInt32(a) | (UInt32(b) << 8) | (UInt32(c) << 16) | (UInt32(d) << 24)
    }
    func slice(_ offset: Int, _ length: Int) -> Data {
        guard offset >= 0, length >= 0, offset + length <= count else { return Data() }
        return subdata(in: offset..<(offset + length))
    }
}

private func rawInflate(_ data: Data, expected: Int) -> Data? {
    guard expected > 0 else { return Data() }
    var dst = [UInt8](repeating: 0, count: expected)
    var n = 0
    dst.withUnsafeMutableBufferPointer { dstPtr in
        data.withUnsafeBytes { src in
            guard let dstBase = dstPtr.baseAddress,
                  let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return }
            n = compression_decode_buffer(dstBase, expected, srcBase, data.count, nil, COMPRESSION_ZLIB)
        }
    }
    guard n > 0 else { return nil }
    return Data(dst[0..<n])
}

@discardableResult
func yxq_log_to(_ path: String) -> Int32 {
    _ = path
    return 0
}

@discardableResult
func yxq_unzip(_ zipPath: String, _ destDir: String) -> Int32 {
    yxq_unzip_impl(zipPath, destDir, scanOnly: false, exeName: "")
}

/// 只解出扫描插件真正需要的文件：Info.plist、Frameworks、PlugIns、根目录 dylib。
/// 微信这类 500MB 主程序不再整体解压，避免手机内存被打满、扫描卡住。
@discardableResult
func yxq_unzip_scan(_ zipPath: String, _ destDir: String, _ exeName: String) -> Int32 {
    yxq_unzip_impl(zipPath, destDir, scanOnly: true, exeName: exeName)
}

/// 只解出「读 App 信息」需要的那几个小文件：Info.plist + 根目录图标 png。
/// 几百 MB 的包也能秒开，不再整包解压（整包解压会卡住主线程、读不出大小和信息）。
@discardableResult
func yxq_unzip_meta(_ zipPath: String, _ destDir: String) -> Int32 {
    yxq_unzip_impl(zipPath, destDir, scanOnly: false, exeName: "", metaOnly: true)
}

private func shouldExtractForMeta(_ name: String) -> Bool {
    let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard parts.count >= 3, parts[0] == "Payload", parts[1].lowercased().hasSuffix(".app") else { return false }
    let rest = Array(parts.dropFirst(2))
    guard rest.count == 1 else { return false }
    let low = rest[0].lowercased()
    if low == "info.plist" { return true }
    if low == "itunesmetadata.plist" { return true }
    if low.hasSuffix(".png") { return true }
    return false
}

private func shouldExtractForScan(_ name: String, _ uncompSize: Int, exeName: String) -> Bool {
    let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard parts.count >= 3, parts[0] == "Payload", parts[1].lowercased().hasSuffix(".app") else { return false }
    let rest = Array(parts.dropFirst(2))
    if rest.count == 1 {
        if rest[0] == "Info.plist" { return true }
        if rest[0].lowercased().hasSuffix(".dylib") { return true }
        if !exeName.isEmpty, rest[0] == exeName, uncompSize <= 80 * 1024 * 1024 { return true }
        return false
    }
    if rest[0] == "Frameworks" || rest[0] == "PlugIns" || rest[0] == "Watch" { return true }
    return false
}

private func yxq_unzip_impl(_ zipPath: String, _ destDir: String, scanOnly: Bool, exeName: String, metaOnly: Bool = false) -> Int32 {
    let fm = FileManager.default
    let dest = URL(fileURLWithPath: destDir, isDirectory: true)
    do {
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        guard let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: zipPath)) else { return -1 }
        defer { try? fh.close() }
        let total = Int((try? fh.seekToEnd()) ?? 0)
        guard total > 22 else { return -2 }

        // 找 EOCD
        let tailLen = min(66_000, total)
        try fh.seek(toOffset: UInt64(total - tailLen))
        let tail = (try? fh.read(upToCount: tailLen)) ?? Data()
        var eocd = -1
        if tail.count >= 22 {
            var i = tail.count - 22
            while i >= 0 {
                if tail.u32(i) == 0x0605_4B50 { eocd = i; break }
                i -= 1
            }
        }
        guard eocd >= 0 else { return -3 }
        let cdCount = Int(tail.u16(eocd + 10))
        let cdOffset = Int(tail.u32(eocd + 16))
        let cdSize = Int(tail.u32(eocd + 12))
        guard cdOffset >= 0, cdSize > 0 else { return -4 }

        try fh.seek(toOffset: UInt64(cdOffset))
        let cd = (try? fh.read(upToCount: cdSize)) ?? Data()
        guard cd.count >= 46 else { return -5 }

        var pos = 0
        for _ in 0..<max(0, cdCount) {
            guard pos + 46 <= cd.count, cd.u32(pos) == 0x0201_4B50 else { break }
            let method = cd.u16(pos + 10)
            let compSize = Int(cd.u32(pos + 20))
            let uncompSize = Int(cd.u32(pos + 24))
            let nameLen = Int(cd.u16(pos + 28))
            let extraLen = Int(cd.u16(pos + 30))
            let commentLen = Int(cd.u16(pos + 32))
            let localOffset = Int(cd.u32(pos + 42))
            let nameData = cd.slice(pos + 46, nameLen)
            guard let rawName = String(data: nameData, encoding: .utf8) else { pos += 46 + nameLen + extraLen + commentLen; continue }
            let name = rawName.replacingOccurrences(of: "\\", with: "/")
            guard !name.hasPrefix("/"), !name.contains("../") else { pos += 46 + nameLen + extraLen + commentLen; continue }
            if metaOnly, !shouldExtractForMeta(name) {
                pos += 46 + nameLen + extraLen + commentLen
                continue
            }
            if scanOnly, !shouldExtractForScan(name, uncompSize, exeName: exeName) {
                pos += 46 + nameLen + extraLen + commentLen
                continue
            }

            // 读本地头，拿到真实数据偏移
            try fh.seek(toOffset: UInt64(localOffset))
            let local = (try? fh.read(upToCount: 30)) ?? Data()
            guard local.count >= 30, local.u32(0) == 0x0403_4B50 else { pos += 46 + nameLen + extraLen + commentLen; continue }
            let lName = Int(local.u16(26))
            let lExtra = Int(local.u16(28))
            let dataOffset = localOffset + 30 + lName + lExtra
            let dst = dest.appendingPathComponent(name)

            if name.hasSuffix("/") {
                try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
            } else {
                try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fh.seek(toOffset: UInt64(dataOffset))
                let comp = (try? fh.read(upToCount: compSize)) ?? Data()
                let out: Data
                if method == 0 {
                    out = comp
                } else if method == 8 {
                    guard let inflated = rawInflate(comp, expected: uncompSize) else {
                        pos += 46 + nameLen + extraLen + commentLen
                        continue
                    }
                    out = inflated
                } else {
                    pos += 46 + nameLen + extraLen + commentLen
                    continue
                }
                try? out.write(to: dst, options: .atomic)
            }
            pos += 46 + nameLen + extraLen + commentLen
        }
        return 0
    } catch {
        return -6
    }
}

/// 直接读 ZIP 中央目录，只返回文件名和原始大小，不解压。
/// 用于兜底：即使某个大包解压失败，也能先把 HBB.dylib / JiDe.dylib 列出来。
func yxq_zip_list(_ zipPath: String) -> String {
    guard let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: zipPath)) else { return "" }
    defer { try? fh.close() }
    let total = Int((try? fh.seekToEnd()) ?? 0)
    guard total > 22 else { return "" }
    let tailLen = min(66_000, total)
    try? fh.seek(toOffset: UInt64(total - tailLen))
    let tail = (try? fh.read(upToCount: tailLen)) ?? Data()
    var eocd = -1
    if tail.count >= 22 {
        var i = tail.count - 22
        while i >= 0 {
            if tail.u32(i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
    }
    guard eocd >= 0 else { return "" }
    let cdCount = Int(tail.u16(eocd + 10))
    let cdOffset = Int(tail.u32(eocd + 16))
    let cdSize = Int(tail.u32(eocd + 12))
    guard cdOffset >= 0, cdSize > 0 else { return "" }
    try? fh.seek(toOffset: UInt64(cdOffset))
    let cd = (try? fh.read(upToCount: cdSize)) ?? Data()
    guard cd.count >= 46 else { return "" }

    var lines: [String] = []
    var pos = 0
    for _ in 0..<max(0, cdCount) {
        guard pos + 46 <= cd.count, cd.u32(pos) == 0x0201_4B50 else { break }
        let uncompSize = Int(cd.u32(pos + 24))
        let nameLen = Int(cd.u16(pos + 28))
        let extraLen = Int(cd.u16(pos + 30))
        let commentLen = Int(cd.u16(pos + 32))
        let nameData = cd.slice(pos + 46, nameLen)
        if let rawName = String(data: nameData, encoding: .utf8) {
            let name = rawName.replacingOccurrences(of: "\\", with: "/")
            if !name.hasPrefix("/"), !name.contains("../") {
                lines.append("\(name)\t\(uncompSize)")
            }
        }
        pos += 46 + nameLen + extraLen + commentLen
    }
    return lines.joined(separator: "\n")
}

/// 无压缩 ZIP（stored），用于本机把目录重新打成 IPA。兼容标准 unzip。
@discardableResult
func yxq_zip(_ baseDir: String, _ outIpa: String, _ level: Int32) -> Int32 {
    _ = level
    let fm = FileManager.default
    let base = URL(fileURLWithPath: baseDir, isDirectory: true)
    guard let en = fm.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey]) else { return -1 }
    var entries: [(String, Data, UInt32)] = []
    for case let url as URL in en {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        let rel = url.path.replacingOccurrences(of: base.path + "/", with: "")
        guard !rel.isEmpty else { continue }
        if values?.isDirectory == true {
            entries.append((rel + "/", Data(), 0))
        } else {
            guard let data = try? Data(contentsOf: url) else { continue }
            entries.append((rel, data, crc32(data)))
        }
    }
    var out = Data()
    var central = Data()
    for (name, data, crc) in entries {
        let nameData = Data(name.utf8)
        let offset = UInt32(out.count)
        var local = Data()
        local.append(contentsOf: [UInt8(0x50), UInt8(0x4B), UInt8(0x03), UInt8(0x04)])
        local.append(u16: 20); local.append(u16: 0); local.append(u16: 0)
        local.append(u16: 0); local.append(u16: 0)
        local.append(u32: crc)
        local.append(u32: UInt32(data.count)); local.append(u32: UInt32(data.count))
        local.append(u16: UInt16(nameData.count)); local.append(u16: 0)
        local.append(nameData); local.append(data)
        out.append(local)

        central.append(contentsOf: [UInt8(0x50), UInt8(0x4B), UInt8(0x01), UInt8(0x02)])
        central.append(u16: 20); central.append(u16: 20); central.append(u16: 0); central.append(u16: 0)
        central.append(u16: 0); central.append(u16: 0)
        central.append(u32: crc)
        central.append(u32: UInt32(data.count)); central.append(u32: UInt32(data.count))
        central.append(u16: UInt16(nameData.count)); central.append(u16: 0); central.append(u16: 0)
        central.append(u16: 0); central.append(u16: 0); central.append(u32: 0)
        central.append(u32: offset)
        central.append(nameData)
    }
    let cdOffset = UInt32(out.count)
    out.append(central)
    out.append(contentsOf: [UInt8(0x50), UInt8(0x4B), UInt8(0x05), UInt8(0x06)])
    out.append(u16: 0); out.append(u16: 0)
    out.append(u16: UInt16(entries.count)); out.append(u16: UInt16(entries.count))
    out.append(u32: UInt32(central.count)); out.append(u32: cdOffset)
    out.append(u16: 0)
    do { try out.write(to: URL(fileURLWithPath: outIpa), options: .atomic); return 0 } catch { return -2 }
}

private func crc32(_ data: Data) -> UInt32 {
    var table = [UInt32](repeating: 0, count: 256)
    for i in 0..<256 {
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        table[i] = c
    }
    var crc: UInt32 = 0xFFFF_FFFF
    for b in data { crc = table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFF_FFFF
}

private extension Data {
    mutating func append(u16 value: UInt16) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }
    mutating func append(u32 value: UInt32) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF),
                            UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)])
    }
}

// MARK: - 真实 zsign 桥接（ZsignSigner Swift Package）

private func yxq_withCStrings<T>(_ strings: [String], _ body: ([UnsafePointer<CChar>]) -> T) -> T {
    func step(_ index: Int, _ acc: [UnsafePointer<CChar>]) -> T {
        if index == strings.count { return body(acc) }
        return strings[index].withCString { ptr in
            var next = acc
            next.append(ptr)
            return step(index + 1, next)
        }
    }
    return step(0, [])
}

func yxq_sign(_ app: String, _ p12: String, _ password: String, _ prov: String,
              _ bundleId: String, _ name: String, _ version: String, _ minOS: String,
              _ icon: String?, _ removeNames: String?,
              _ weakInject: Int32, _ removePlugins: Int32, _ removeWatch: Int32,
              _ removeUISupported: Int32, _ enableDocs: Int32, _ removeProvision: Int32) -> Int32 {
    let values = [app, p12, password, prov, bundleId, name, version, minOS,
                  icon ?? "", removeNames ?? ""]
    return yxq_withCStrings(values) { p in
        yxq_c_sign(p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9],
                   weakInject, removePlugins, removeWatch, removeUISupported, enableDocs, removeProvision)
    }
}

func yxq_inject(_ executable: String, _ dylib: String, _ weak: Int32) -> Int32 {
    return executable.withCString { e in
        dylib.withCString { d in
            yxq_c_inject(e, d, weak)
        }
    }
}

/// 把现代 AES-256 / PBES2 的 p12 转成 SecPKCS12Import 能读的旧版 3DES p12。
func yxq_p12_to_legacy(_ input: String, _ output: String, _ password: String) -> Int32 {
    return input.withCString { i in
        output.withCString { o in
            password.withCString { p in
                yxq_c_p12_to_legacy(i, o, p)
            }
        }
    }
}
