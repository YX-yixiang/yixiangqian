import Foundation

/// 读取 Mach-O 的依赖库与 LC_RPATH，用于签名页显示插件关系。
struct MachOInfo: Hashable {
    var installName: String = ""
    var dependencies: [String] = []
    var rpaths: [String] = []
    var architectures: [String] = []

    var isReadable: Bool { !architectures.isEmpty }

    /// 过滤系统库和 Swift 运行库，只保留插件自己的依赖。
    var displayDependencies: [String] {
        var seen = Set<String>()
        return dependencies.compactMap { raw -> String? in
            let name = Self.shortName(raw)
            guard !name.isEmpty else { return nil }

            let lower = raw.lowercased()
            if lower.hasPrefix("/usr/lib/") || lower.hasPrefix("/system/library/") {
                return nil
            }
            if lower.hasPrefix("@rpath/libswift") || lower.hasPrefix("@executable_path/frameworks/libswift") {
                return nil
            }
            let base = name.lowercased()
            if base.hasPrefix("libswift") || base == "libobjc" || base == "libsystem" ||
                base.hasPrefix("libc++") || base.hasPrefix("libz.") || base.hasPrefix("libsqlite") ||
                base.hasPrefix("libxml") || base.hasPrefix("libembedded") || base.hasPrefix("libllvm") ||
                base.hasPrefix("libclang") {
                return nil
            }
            if !installName.isEmpty, raw == installName { return nil }
            if seen.insert(name).inserted { return name }
            return nil
        }
    }

    static func shortName(_ path: String) -> String {
        let p = path.replacingOccurrences(of: "\\", with: "/")
        if let range = p.range(of: ".framework/") {
            let head = String(p[..<range.lowerBound])
            let framework = (head as NSString).lastPathComponent
            return framework.isEmpty ? "Framework" : framework + ".framework"
        }
        if p.hasSuffix(".framework") {
            return (p as NSString).lastPathComponent
        }
        let last = (p as NSString).lastPathComponent
        if last.hasSuffix(".dylib") || last.hasSuffix(".bundle") {
            return last
        }
        return last.isEmpty ? p : last
    }
}

private final class MachOInfoBox: NSObject {
    let info: MachOInfo
    init(_ info: MachOInfo) { self.info = info }
}

enum MachOInspector {
    private static let cache = NSCache<NSString, MachOInfoBox>()

    static func inspect(_ url: URL) -> MachOInfo {
        let key = "\(url.path)|\(fileStamp(url))" as NSString
        if let box = cache.object(forKey: key) { return box.info }
        let info = parse(url)
        cache.setObject(MachOInfoBox(info), forKey: key)
        return info
    }

    /// 传入插件路径（dylib / framework / appex），自动找到里面的 Mach-O。
    static func inspectPlugin(at path: String) -> MachOInfo {
        let url = URL(fileURLWithPath: path)
        return inspect(pluginBinary(url))
    }

    static func pluginBinary(_ url: URL) -> URL {
        let ext = url.pathExtension.lowercased()
        if ext == "dylib" || ext == "bundle" { return url }
        if ext == "framework" || ext == "appex" {
            let folder = url.lastPathComponent
            let defaultName = (folder as NSString).deletingPathExtension
            let info = url.appendingPathComponent("Info.plist")
            if let data = try? Data(contentsOf: info),
               let any = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
               let pl = any as? [String: Any],
               let exe = pl["CFBundleExecutable"] as? String, !exe.isEmpty {
                let candidate = url.appendingPathComponent(exe)
                if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            }
            return url.appendingPathComponent(defaultName)
        }
        return url
    }

    private static func fileStamp(_ url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return "" }
        return "\(values.fileSize ?? 0)-\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
    }

    private static func parse(_ url: URL) -> MachOInfo {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return MachOInfo() }
        defer { try? handle.close() }

        func read(offset: UInt64, count: Int) -> Data {
            guard count > 0 else { return Data() }
            do {
                try handle.seek(toOffset: offset)
                return (try handle.read(upToCount: count)) ?? Data()
            } catch { return Data() }
        }

        let head = read(offset: 0, count: 4096)
        guard head.count >= 8 else { return MachOInfo() }
        var archOffset: UInt64 = 0
        var magic = head.u32be(0)

        if magic == 0xcafebabe || magic == 0xcafebabf {
            let is64 = magic == 0xcafebabf
            let count = Int(head.u32be(4))
            let entrySize = is64 ? 32 : 20
            guard count > 0, count < 64 else { return MachOInfo() }
            let tableSize = count * entrySize + 8
            let table = tableSize <= head.count ? head : read(offset: 0, count: tableSize)
            guard table.count >= tableSize else { return MachOInfo() }

            var chosen = -1
            for i in 0..<count {
                let p = 8 + i * entrySize
                let cpu = table.u32be(p)
                if cpu == 0x0100000c { chosen = i; break }
            }
            if chosen < 0, count > 0 { chosen = 0 }
            let p = 8 + chosen * entrySize
            if is64 {
                archOffset = (UInt64(table.u32be(p + 8)) << 32) | UInt64(table.u32be(p + 12))
            } else {
                archOffset = UInt64(table.u32be(p + 8))
            }
        }

        let headerSize = 32
        let header = read(offset: archOffset, count: headerSize)
        guard header.count >= headerSize else { return MachOInfo() }
        magic = header.u32le(0)
        guard magic == 0xfeedfacf || magic == 0xfeedface else { return MachOInfo() }

        let cputype = header.u32le(4)
        let ncmds = Int(header.u32le(16))
        let sizeofcmds = Int(header.u32le(20))
        guard ncmds > 0, ncmds < 4096, sizeofcmds > 0, sizeofcmds < 8_000_000 else { return MachOInfo() }

        let commands = read(offset: archOffset + UInt64(headerSize), count: sizeofcmds)
        guard commands.count >= sizeofcmds else { return MachOInfo() }

        var dependencies: [String] = []
        var rpaths: [String] = []
        var installName = ""
        var cursor = 0

        for _ in 0..<ncmds {
            guard cursor + 8 <= commands.count else { break }
            let cmd = commands.u32le(cursor)
            let cmdsize = Int(commands.u32le(cursor + 4))
            guard cmdsize >= 8, cursor + cmdsize <= commands.count else { break }

            switch cmd {
            case 0x0d: // LC_ID_DYLIB
                if let s = commands.string(at: cursor, offsetField: 8, limit: cmdsize) { installName = s }
            case 0x0c, 0x80000018, 0x8000001f, 0x80000023: // load / weak / reexport / upward
                if let s = commands.string(at: cursor, offsetField: 8, limit: cmdsize), !s.isEmpty {
                    dependencies.append(s)
                }
            case 0x8000001c: // LC_RPATH
                if let s = commands.string(at: cursor, offsetField: 8, limit: cmdsize), !s.isEmpty {
                    rpaths.append(s)
                }
            default:
                break
            }
            cursor += cmdsize
        }

        let arch: String
        switch cputype {
        case 0x0100000c: arch = "arm64"
        case 0x01000007: arch = "x86_64"
        case 12: arch = "arm"
        default: arch = "cpu-\(cputype)"
        }

        return MachOInfo(installName: installName,
                         dependencies: dependencies,
                         rpaths: rpaths,
                         architectures: [arch])
    }
}

private extension Data {
    func u32le(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        let a = self[index(startIndex, offsetBy: offset)]
        let b = self[index(startIndex, offsetBy: offset + 1)]
        let c = self[index(startIndex, offsetBy: offset + 2)]
        let d = self[index(startIndex, offsetBy: offset + 3)]
        return UInt32(a) | (UInt32(b) << 8) | (UInt32(c) << 16) | (UInt32(d) << 24)
    }

    func u32be(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        let a = self[index(startIndex, offsetBy: offset)]
        let b = self[index(startIndex, offsetBy: offset + 1)]
        let c = self[index(startIndex, offsetBy: offset + 2)]
        let d = self[index(startIndex, offsetBy: offset + 3)]
        return (UInt32(a) << 24) | (UInt32(b) << 16) | (UInt32(c) << 8) | UInt32(d)
    }

    func string(at commandOffset: Int, offsetField: Int, limit: Int) -> String? {
        guard commandOffset + offsetField + 4 <= count else { return nil }
        let rel = Int(u32le(commandOffset + offsetField))
        guard rel >= 8, rel < limit else { return nil }
        let start = commandOffset + rel
        guard start < commandOffset + limit, start < count else { return nil }
        var end = start
        while end < commandOffset + limit, end < count, self[index(startIndex, offsetBy: end)] != 0 { end += 1 }
        guard end > start else { return nil }
        return String(data: subdata(in: start..<end), encoding: .utf8)
    }
}
