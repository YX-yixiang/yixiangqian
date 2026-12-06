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
    func u64(_ offset: Int) -> UInt64 {
        guard offset + 8 <= count else { return 0 }
        return UInt64(u32(offset)) | (UInt64(u32(offset + 4)) << 32)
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
    // IPA 顶层的 iTunesArtwork / icon.png：很多包（尤其别人签好的包）图标只在这里，
    // 以前只解 Payload/*.app/ 根层，这类包一律读不出图标。
    if parts.count == 1 {
        let low = parts[0].lowercased()
        if low.hasPrefix("itunesartwork") { return true }
        if low == "icon.png" || low == "appicon.png" { return true }
        return false
    }
    guard parts.count >= 3, parts[0] == "Payload", parts[1].lowercased().hasSuffix(".app") else { return false }
    let rest = Array(parts.dropFirst(2))
    guard rest.count == 1 else { return false }
    let low = rest[0].lowercased()
    if low == "info.plist" { return true }
    if low == "itunesmetadata.plist" { return true }
    if low.hasPrefix("itunesartwork") { return true }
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

/// 读 ZIP 中央目录（含 zip64）。打包校验 / 解包 / 列表共用同一份解析，避免两边口径不一致。
private func yxq_read_central(_ fh: FileHandle) -> (cd: Data, count: Int)? {
    let total = Int((try? fh.seekToEnd()) ?? 0)
    guard total > 22 else { return nil }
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
    guard eocd >= 0 else { return nil }
    var count = Int(tail.u16(eocd + 10))
    var cdOffset = Int(tail.u32(eocd + 16))
    var cdSize = Int(tail.u32(eocd + 12))
    // zip64：EOCD 里这些字段是 0xFFFF / 0xFFFFFFFF 时，真值在 zip64 EOCD 记录里
    if count == 0xFFFF || cdOffset == 0xFFFF_FFFF || cdSize == 0xFFFF_FFFF {
        let locPos = eocd - 20
        if locPos >= 0, tail.u32(locPos) == 0x0706_4B50 {
            let z64Off = Int(tail.u64(locPos + 8))
            try? fh.seek(toOffset: UInt64(z64Off))
            if let z = try? fh.read(upToCount: 56), z.count >= 56, z.u32(0) == 0x0606_4B50 {
                count = Int(z.u64(32))
                cdSize = Int(z.u64(40))
                cdOffset = Int(z.u64(48))
            }
        }
    }
    guard cdOffset >= 0, cdSize > 0 else { return nil }
    try? fh.seek(toOffset: UInt64(cdOffset))
    let cd = (try? fh.read(upToCount: cdSize)) ?? Data()
    guard cd.count >= 46 else { return nil }
    return (cd, count)
}

/// 条目真实尺寸 / 压缩尺寸 / 本地头偏移。zip64 时中央目录里写 0xFFFFFFFF，真值在 extra 的 0x0001 字段。
private func yxq_entry_fields(_ cd: Data, _ pos: Int, _ nameLen: Int, _ extraLen: Int) -> (size: Int, comp: Int, offset: Int) {
    var size = Int(cd.u32(pos + 24))
    var comp = Int(cd.u32(pos + 20))
    var off = Int(cd.u32(pos + 42))
    if size == 0xFFFF_FFFF || comp == 0xFFFF_FFFF || off == 0xFFFF_FFFF {
        let ex = cd.slice(pos + 46 + nameLen, extraLen)
        var p = 0
        while p + 4 <= ex.count {
            let tag = Int(ex.u16(p))
            let len = Int(ex.u16(p + 2))
            if tag == 0x0001 {
                var q = p + 4
                let end = min(p + 4 + len, ex.count)
                if size == 0xFFFF_FFFF, q + 8 <= end { size = Int(ex.u64(q)); q += 8 }
                if comp == 0xFFFF_FFFF, q + 8 <= end { comp = Int(ex.u64(q)); q += 8 }
                if off == 0xFFFF_FFFF, q + 8 <= end { off = Int(ex.u64(q)); q += 8 }
                break
            }
            p += 4 + len
        }
    }
    return (size, comp, off)
}

private func yxq_unzip_impl(_ zipPath: String, _ destDir: String, scanOnly: Bool, exeName: String, metaOnly: Bool = false) -> Int32 {
    let fm = FileManager.default
    let dest = URL(fileURLWithPath: destDir, isDirectory: true)
    do {
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        guard let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: zipPath)) else { return -1 }
        defer { try? fh.close() }
        guard let central = yxq_read_central(fh) else { return -3 }
        let cd = central.cd
        let cdCount = central.count

        var pos = 0
        for _ in 0..<max(0, cdCount) {
            guard pos + 46 <= cd.count, cd.u32(pos) == 0x0201_4B50 else { break }
            let method = cd.u16(pos + 10)
            let nameLen = Int(cd.u16(pos + 28))
            let extraLen = Int(cd.u16(pos + 30))
            let commentLen = Int(cd.u16(pos + 32))
            let fields = yxq_entry_fields(cd, pos, nameLen, extraLen)
            let compSize = fields.comp
            let uncompSize = fields.size
            let localOffset = fields.offset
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
                let dmode = (cd.u32(pos + 38) >> 16) & 0o777
                if dmode != 0 {
                    try? fm.setAttributes([.posixPermissions: NSNumber(value: dmode)], ofItemAtPath: dst.path)
                }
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
                // 原包的 Unix 属性必须还原：符号链接要建成链接，可执行位要留住。
                // 以前一律当普通文件 0644 写出，主程序和 Frameworks 里的可执行位全丢，
                // 符号链接还被写成「内容是目标路径」的普通文件，装出来的包是坏的。
                let ext = cd.u32(pos + 38)
                let fmode = ext >> 16
                if (fmode & 0o170000) == 0o120000 {
                    let target = String(data: out, encoding: .utf8) ?? ""
                    if !target.isEmpty {
                        try? fm.removeItem(at: dst)
                        try? fm.createSymbolicLink(atPath: dst.path, withDestinationPath: target)
                    }
                } else {
                    try? out.write(to: dst, options: .atomic)
                    let perm = fmode & 0o7777
                    if perm != 0 {
                        try? fm.setAttributes([.posixPermissions: NSNumber(value: perm)], ofItemAtPath: dst.path)
                    }
                }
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
    guard let central = yxq_read_central(fh) else { return "" }
    let cd = central.cd
    let cdCount = central.count

    var lines: [String] = []
    var pos = 0
    for _ in 0..<max(0, cdCount) {
        guard pos + 46 <= cd.count, cd.u32(pos) == 0x0201_4B50 else { break }
        let nameLen = Int(cd.u16(pos + 28))
        let extraLen = Int(cd.u16(pos + 30))
        let commentLen = Int(cd.u16(pos + 32))
        let realSize = yxq_entry_fields(cd, pos, nameLen, extraLen).size
        let nameData = cd.slice(pos + 46, nameLen)
        if let rawName = String(data: nameData, encoding: .utf8) {
            let name = rawName.replacingOccurrences(of: "\\", with: "/")
            if !name.hasPrefix("/"), !name.contains("../") {
                lines.append("\(name)\t\(realSize)")
            }
        }
        pos += 46 + nameLen + extraLen + commentLen
    }
    return lines.joined(separator: "\n")
}

/// 无压缩 ZIP（stored）：流式写盘。几百 MB、上万条目的包也不会把内存吃爆。
/// 旧实现是「每个文件整包读进内存 + 整份 zip 拼在一个 Data 里」，446MB 的小红书直接把条目丢掉，
/// 打出来的 IPA iOS 读不了 —— 「装完图标消失」就是这么来的。
/// 打包器最后一次失败/跳过条目的原因，pack 失败时打进日志，省得只知道一个返回码。
var yxqZipLastError = ""

/// 把一个文件压成 raw deflate（RFC1951，不带 zlib 头），写到 dst，返回压缩后字节数。
/// 用 Compression 框架的 COMPRESSION_ZLIB —— 它产出的就是 ZIP method 8 需要的裸 deflate。
/// 全程 1MB 进 / 64KB 出流式处理，几百 MB 的主程序也不吃内存。
private func yxq_deflate_file(_ src: URL, _ dst: URL) -> UInt64? {
    let fm = FileManager.default
    fm.createFile(atPath: dst.path, contents: nil, attributes: nil)
    guard let inH = try? FileHandle(forReadingFrom: src),
          let outH = try? FileHandle(forWritingTo: dst) else { return nil }
    defer { try? inH.close(); try? outH.close() }

    let srcCap = 1 << 20
    let dstCap = 1 << 16
    let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: srcCap)
    let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCap)
    defer { srcBuf.deallocate(); dstBuf.deallocate() }

    var stream = compression_stream(dst_ptr: dstBuf, dst_size: dstCap,
                                    src_ptr: UnsafePointer(srcBuf), src_size: 0, state: nil)
    guard compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
    defer { compression_stream_destroy(&stream) }

    var total: UInt64 = 0
    while true {
        let chunk = inH.readData(ofLength: srcCap)
        let eof = chunk.isEmpty
        if !chunk.isEmpty { chunk.copyBytes(to: srcBuf, count: chunk.count) }
        stream.src_ptr = UnsafePointer(srcBuf)
        stream.src_size = chunk.count
        repeat {
            stream.dst_ptr = dstBuf
            stream.dst_size = dstCap
            let st = compression_stream_process(&stream, eof ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            if st == COMPRESSION_STATUS_ERROR { return nil }
            let produced = dstCap - stream.dst_size
            if produced > 0 {
                outH.write(Data(bytes: dstBuf, count: produced))
                total += UInt64(produced)
            }
            if st == COMPRESSION_STATUS_END { break }
        } while stream.src_size > 0 || stream.dst_size == 0
        if eof { break }
    }
    return total
}

@discardableResult
func yxq_zip_stream(_ baseDir: String, _ outIpa: String, _ level: Int32) -> Int32 {
    yxqZipLastError = ""
    let fm = FileManager.default
    let base = URL(fileURLWithPath: baseDir, isDirectory: true)
    guard let en = fm.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
        yxqZipLastError = "枚举目录失败：\(baseDir)"
        return -1
    }
    var items: [(rel: String, url: URL, isDir: Bool)] = []
    while let url = en.nextObject() as? URL {
        let rel = url.path.replacingOccurrences(of: base.path + "/", with: "")
        if rel.isEmpty { continue }
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        items.append((rel, url, isDir))
    }
    items.sort { $0.rel < $1.rel }
    if items.isEmpty { yxqZipLastError = "工作区里一个文件都没有"; return -3 }

    fm.createFile(atPath: outIpa, contents: nil, attributes: nil)
    guard let fh = try? FileHandle(forWritingTo: URL(fileURLWithPath: outIpa)) else {
        yxqZipLastError = "输出文件打不开：\(outIpa)"
        return -2
    }

    var offset: UInt64 = 0
    var central = Data()
    var count: UInt64 = 0
    var failed = false

    func write(_ data: Data) {
        fh.write(data)
        offset += UInt64(data.count)
    }

    for item in items {
        if failed { yxqZipLastError = "上一条目写失败，已中止：" + yxqZipLastError; return -4 }
        let name = item.isDir ? item.rel + "/" : item.rel
        guard let nameData = name.data(using: .utf8), nameData.count < 0xFFFF else {
            yxqZipLastError = "文件名无法编码或超长，跳过：\(name)"
            continue
        }
        // 中文 / emoji 名一定要打 UTF-8 标志位，不然系统按 CP437 解码，解包找不到 Payload/xxx.app
        let flag: UInt16 = nameData.contains(where: { $0 >= 0x80 }) ? 0x0800 : 0
        let isLink = (try? item.url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
        let attrs = try? fm.attributesOfItem(atPath: item.url.path)
        var perms = (attrs?[.posixPermissions] as? NSNumber)?.uint32Value ?? (item.isDir ? 0o755 : 0o644)
        // 可执行位兜底：主程序 / 动态库要是丢了 +x，系统装上去也起不来。
        // 认 Mach-O 魔数（thin 32/64、大小端、fat），命中就补 0755。
        if !isLink, !item.isDir, (perms & 0o111) == 0 {
            if let h = try? FileHandle(forReadingFrom: item.url) {
                let mg = [UInt8]((try? h.read(upToCount: 4)) ?? Data())
                try? h.close()
                if mg.count == 4 {
                    let ml = UInt32(mg[0]) | (UInt32(mg[1]) << 8) | (UInt32(mg[2]) << 16) | (UInt32(mg[3]) << 24)
                    let mb = (UInt32(mg[0]) << 24) | (UInt32(mg[1]) << 16) | (UInt32(mg[2]) << 8) | UInt32(mg[3])
                    if ml == 0xFEED_FACE || ml == 0xFEED_FACF || ml == 0xCEFA_EDFE || ml == 0xCFFA_EDFE
                        || mb == 0xCAFE_BABE || mb == 0xCAFE_BABF {
                        perms |= 0o755
                    }
                }
            }
        }
        let mode: UInt32 = (isLink ? 0o120000 : (item.isDir ? 0o040000 : 0o100000)) | (perms & 0o777)

        var size: UInt64 = 0
        var crc: UInt32 = 0
        var linkTarget: Data?
        var src: FileHandle?
        if isLink {
            let dest = (try? fm.destinationOfSymbolicLink(atPath: item.url.path)) ?? ""
            let d = Data(dest.utf8)
            linkTarget = d
            size = UInt64(d.count)
            crc = crc32(d)
        } else if !item.isDir {
            // 先确认文件真的能打开再写头，打不开就整条跳过，避免「写了头没写数据」把整包搞坏
            guard let h = try? FileHandle(forReadingFrom: item.url) else {
                yxqZipLastError = "源文件打不开，跳过：\(item.rel)"
                continue
            }
            src = h
            size = UInt64(((try? h.seekToEnd()) ?? 0))
            try? h.seek(toOffset: 0)
            crc = crc32(handle: h)
            try? h.seek(toOffset: 0)
        }

        let localOffset = offset
        // 压缩：LC 实测能装的包用的是 deflate（method 8），我们之前一律 stored，这里对齐。
        // 先压到临时文件拿到压缩后长度，再写头，避免用 data descriptor。
        var method: UInt16 = 0
        var compSize = size
        var defTmp: URL?
        if !isLink, !item.isDir, size > 0, level > 0 {
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("yxq-def-" + UUID().uuidString)
            if let n = yxq_deflate_file(item.url, tmp), n > 0, n < size {
                method = 8
                compSize = n
                defTmp = tmp
            } else {
                try? fm.removeItem(at: tmp)
            }
        }
        let big = size > 0xFFFF_FFFE || compSize > 0xFFFF_FFFE || localOffset > 0xFFFF_FFFE
        var extraLocal = Data()
        if big {
            extraLocal.append(u16: 0x0001); extraLocal.append(u16: 16)
            extraLocal.append(u64: size); extraLocal.append(u64: compSize)
        }
        var lh = Data([0x50, 0x4B, 0x03, 0x04])
        lh.append(u16: big ? 45 : 20); lh.append(u16: flag); lh.append(u16: method)
        lh.append(u16: 0); lh.append(u16: 0x21)
        lh.append(u32: crc)
        lh.append(u32: big ? 0xFFFF_FFFF : UInt32(compSize))
        lh.append(u32: big ? 0xFFFF_FFFF : UInt32(size))
        lh.append(u16: UInt16(nameData.count)); lh.append(u16: UInt16(extraLocal.count))
        lh.append(nameData); lh.append(extraLocal)
        write(lh)

        if let linkTarget {
            write(linkTarget)
        } else if let defTmp {
            if let dh = try? FileHandle(forReadingFrom: defTmp) {
                while true {
                    let chunk = dh.readData(ofLength: 1 << 20)
                    if chunk.isEmpty { break }
                    write(chunk)
                }
                try? dh.close()
            } else {
                yxqZipLastError = "压缩临时文件读不回来：\(item.rel)"
                failed = true
            }
            try? fm.removeItem(at: defTmp)
            if let src { try? src.close() }
        } else if let src {
            while true {
                let chunk = src.readData(ofLength: 1 << 20)
                if chunk.isEmpty { break }
                write(chunk)
            }
            try? src.close()
        }

        var extraCentral = Data()
        if big {
            extraCentral.append(u16: 0x0001); extraCentral.append(u16: 24)
            extraCentral.append(u64: size); extraCentral.append(u64: compSize); extraCentral.append(u64: localOffset)
        }
        var ch = Data([0x50, 0x4B, 0x01, 0x02])
        ch.append(u16: 0x031E); ch.append(u16: big ? 45 : 20); ch.append(u16: flag); ch.append(u16: method)
        ch.append(u16: 0); ch.append(u16: 0x21)
        ch.append(u32: crc)
        ch.append(u32: big ? 0xFFFF_FFFF : UInt32(compSize))
        ch.append(u32: big ? 0xFFFF_FFFF : UInt32(size))
        ch.append(u16: UInt16(nameData.count)); ch.append(u16: UInt16(extraCentral.count))
        // 中央目录固定头必须正好 46 字节：commentLen(32) diskStart(34) internalAttr(36) externalAttr(38) localOffset(42)
        // 之前这里多写了一个 u16，头变成 48 字节，名字整体后移 2 字节 —— 读包只能读出 1 条乱名条目，
        // 系统同样读不出 Payload/xxx.app，于是「装完图标被收走」。
        ch.append(u16: 0)                                   // 32 commentLen
        ch.append(u16: 0)                                   // 34 diskStart
        ch.append(u16: 0)                                   // 36 internalAttr
        ch.append(u32: (mode << 16) | (item.isDir ? 0x10 : 0)) // 38 externalAttr
        ch.append(u32: big ? 0xFFFF_FFFF : UInt32(localOffset)) // 42 localOffset
        ch.append(nameData); ch.append(extraCentral)
        assert(ch.count == 46 + nameData.count + extraCentral.count)
        central.append(ch)
        count += 1
    }

    let cdOffset = offset
    write(central)
    let cdSize = UInt64(central.count)
    let needZ64 = count > 0xFFFF || cdSize > 0xFFFF_FFFE || cdOffset > 0xFFFF_FFFE

    var eocd = Data([0x50, 0x4B, 0x05, 0x06])
    eocd.append(u16: 0); eocd.append(u16: 0)
    eocd.append(u16: needZ64 ? 0xFFFF : UInt16(truncatingIfNeeded: count))
    eocd.append(u16: needZ64 ? 0xFFFF : UInt16(truncatingIfNeeded: count))
    eocd.append(u32: needZ64 ? 0xFFFF_FFFF : UInt32(truncatingIfNeeded: cdSize))
    eocd.append(u32: needZ64 ? 0xFFFF_FFFF : UInt32(truncatingIfNeeded: cdOffset))
    eocd.append(u16: 0)

    if needZ64 {
        let z64Start = offset
        var z = Data([0x50, 0x4B, 0x06, 0x06])
        z.append(u64: 44)
        z.append(u16: 45); z.append(u16: 45)
        z.append(u32: 0); z.append(u32: 0)
        z.append(u64: count); z.append(u64: count)
        z.append(u64: cdSize); z.append(u64: cdOffset)
        write(z)
        var loc = Data([0x50, 0x4B, 0x06, 0x07])
        loc.append(u32: 0); loc.append(u64: z64Start); loc.append(u32: 1)
        write(loc)
    }
    write(eocd)
    try? fh.close()
    return count > 0 ? 0 : -3
}

/// 分块算 CRC（不整文件进内存）
private func crc32(handle: FileHandle) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    while true {
        let d = handle.readData(ofLength: 1 << 20)
        if d.isEmpty { break }
        d.withUnsafeBytes { raw in
            for b in raw { crc = yxqCRCTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        }
    }
    return crc ^ 0xFFFF_FFFF
}
private let yxqCRCTable: [UInt32] = {
    var table = [UInt32](repeating: 0, count: 256)
    for i in 0..<256 {
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        table[i] = c
    }
    return table
}()

/// 分块算 CRC，不整文件进内存
private func fileCRC32(_ url: URL) -> UInt32 {
    guard let f = try? FileHandle(forReadingFrom: url) else { return 0 }
    var crc: UInt32 = 0xFFFF_FFFF
    while true {
        let d = f.readData(ofLength: 1 << 20)
        if d.isEmpty { break }
        d.withUnsafeBytes { raw in
            for b in raw { crc = yxqCRCTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        }
    }
    try? f.close()
    return crc ^ 0xFFFF_FFFF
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
    mutating func append(u64 value: UInt64) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF), UInt8((value >> 32) & 0xFF), UInt8((value >> 40) & 0xFF), UInt8((value >> 48) & 0xFF), UInt8((value >> 56) & 0xFF)])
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
