//
//  LocalSign.swift
//  艺祥签
//
//  本地签名：zsign 静态库直接编进 App，签名不再走服务器
//

import Foundation
import SwiftUI
import AVFoundation
import Compression
import Darwin
import Network
import ObjectiveC
import Security
import UniformTypeIdentifiers
import UIKit

// MARK: - 本地证书

struct LocalCert: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var p12Path: String
    var provPath: String
    var password: String
    var bundleId: String
    var teamId: String
    var expireAt: String
    var deviceCount: Int

    // 以下为「证书检测」增强字段，老数据没有这些键时为 nil，不影响解码
    var certType: String?
    var teamName: String?
    var notBefore: String?
    var serialNumber: String?
    var allDevices: Bool?
    var canDebug: Bool?
    var entitlements: [String]?
    var profileUuid: String?
    var createdProfileAt: String?

    /// 同一本证书可以绑多份描述文件（通配的、绑定具体 id 的都留着）。
    /// 旧版只存一份、后导入的会把前一份覆盖掉，导致明明有通配描述文件却用不上。
    var extraProvPaths: [String]?

    /// 沙盒路径会随重装/更新变化，所以存相对路径，用的时候再解析成当前容器的绝对路径
    var p12Resolved: String { LocalCertStore.resolve(p12Path) }
    var provResolved: String { LocalCertStore.resolve(provPath) }

    var hasP12: Bool { !p12Resolved.isEmpty }
    var hasProfile: Bool { !provResolved.isEmpty }
    var fileName: String { (p12Path as NSString).lastPathComponent }

    /// 证书类型：企业证书 / 开发证书 / 发布证书 / 设备授权
    var typeText: String {
        if let t = certType, !t.isEmpty { return t }
        if allDevices == true { return "企业证书" }
        if deviceCount > 0 { return canDebug == true ? "开发证书" : "设备授权证书" }
        return "未知类型"
    }
}

/// 打包器最后一次失败的具体原因，直接拼进错误提示，不用翻日志也能看到。
var yxqPackFailReason = ""

enum LocalSignError: LocalizedError {
    case noCert
    case badPassword
    case badProfile
    case unzip
    case signFailed(String)
    case zip
    case engineMissing
    case fairPlay(String)

    var errorDescription: String? {
        switch self {
        case .noCert: return "还没有导入证书，请到「文件 → 导入的证书」里导入 .p12 和 .mobileprovision"
        case .badPassword: return "p12 密码不正确，无法读取私钥"
        case .badProfile: return "描述文件缺失或无法解析"
        case .unzip: return "IPA 解压失败，文件可能损坏"
        case .signFailed(let s): return "本地签名失败：\(s)"
        case .zip:
            // 以前只报一句「打包失败」，用户看不到任何细节。把打包器记下的真实原因直接带进错误文案。
            return yxqPackFailReason.isEmpty ? "签名后重新打包失败（详情见「我的 → 运行日志」）"
                                           : "签名后重新打包失败：\(yxqPackFailReason)"
        case .fairPlay(let s): return "此 IPA 未砸壳：\(s) 仍是 App Store FairPlay 加密。重签后系统会因 sinf 校验失败拒装（错误码 61），换证书也没用。请先用砸壳后的包再签。"
        case .engineMissing: return "当前这个包还没启用本地签名引擎（zsign 静态库），下一版构建开启"
        }
    }
}

@MainActor
final class LocalCertStore: ObservableObject {
    static let shared = LocalCertStore()

    @Published private(set) var items: [LocalCert] = []

    private let key = "yxq.local.certs"

    nonisolated static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    nonisolated static var certsDir: URL {
        let d = documents.appendingPathComponent("Certs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    private var dir: URL { Self.certsDir }

    /// 相对路径或旧版绝对路径 → 当前容器里的真实路径（找不到返回空串）
    nonisolated static func resolve(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        let fm = FileManager.default
        let name = (path as NSString).lastPathComponent
        if path.hasPrefix("/") {
            if fm.fileExists(atPath: path) { return path }
            let cand = certsDir.appendingPathComponent(name).path
            if fm.fileExists(atPath: cand) { return cand }
            // 兼容旧版把证书存在别处的情况，全盘找一次
            if let found = find(name: name, in: documents) { return found.path }
            return ""
        }
        let cand = documents.appendingPathComponent(path).path
        if fm.fileExists(atPath: cand) { return cand }
        let c2 = certsDir.appendingPathComponent(name).path
        return fm.fileExists(atPath: c2) ? c2 : ""
    }

    nonisolated private static func find(name: String, in dir: URL, depth: Int = 3) -> URL? {
        guard depth >= 0 else { return nil }
        let fm = FileManager.default
        let list = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [])) ?? []
        for u in list {
            if u.lastPathComponent == name { return u }
        }
        for u in list where (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            if let r = find(name: name, in: u, depth: depth - 1) { return r }
        }
        return nil
    }

    init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([LocalCert].self, from: data) else { return }
        var changed = false
        items = list.map { c in
            var c = c
            if c.p12Path.hasPrefix("/") && LocalCertStore.resolve(c.p12Path).isEmpty {
                c.p12Path = "Certs/" + (c.p12Path as NSString).lastPathComponent
                changed = true
            }
            if c.provPath.hasPrefix("/") && LocalCertStore.resolve(c.provPath).isEmpty {
                c.provPath = "Certs/" + (c.provPath as NSString).lastPathComponent
                changed = true
            }
            return c
        }
        items = dedupe(items)
        if changed || items.count != list.count { save() }
    }

    /// 同一本证书可能被自动导入多次：只按 p12 文件内容去重，保留最早一条。
    /// 以前按 team + bundleId + 到期时间 + 名称 去重，会把同团队同名的「另一本证书」当成重复，
    /// 连 p12 文件一起从沙盒删掉 —— 一个 UDID 有 2 本证书却只剩 1 本，就是这里删的。
    private func dedupe(_ list: [LocalCert]) -> [LocalCert] {
        var indexByKey: [String: Int] = [:]
        var kept: [LocalCert] = []
        let fm = FileManager.default
        for cert in list {
            let bytes = cert.p12Resolved.isEmpty ? Data() : ((try? Data(contentsOf: URL(fileURLWithPath: cert.p12Resolved))) ?? Data())
            // 读不到 p12 的一律保留，绝不因为「看起来像重复」就删用户的证书
            let key = bytes.isEmpty ? ("id:" + cert.id) : ("p12:" + String(bytes.hashValue))
            if let idx = indexByKey[key] {
                var main = kept[idx]
                var extras = main.extraProvPaths ?? []
                // 重复卡片名下的描述文件全部收进主卡片，一份都不丢
                for rel in [cert.provPath] + (cert.extraProvPaths ?? []) where !rel.isEmpty {
                    if rel == main.provPath || extras.contains(rel) { continue }
                    if Self.resolve(rel).isEmpty { continue }
                    extras.append(rel)
                }
                if main.provPath.isEmpty, !cert.provPath.isEmpty { main.provPath = cert.provPath }
                main.extraProvPaths = extras.isEmpty ? nil : extras
                kept[idx] = main
                // 只删重复卡片自己的 p12；描述文件已被主卡片接管，不能删
                let dup = cert.p12Resolved
                if !dup.isEmpty, dup != main.p12Resolved { try? fm.removeItem(atPath: dup) }
                continue
            }
            indexByKey[key] = kept.count
            kept.append(cert)
        }
        return kept
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func copy(_ url: URL, ext: String, uid: String) throws -> URL {
        let dst = dir.appendingPathComponent("\(uid).\(ext)")
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if FileManager.default.fileExists(atPath: dst.path) {
            try FileManager.default.removeItem(at: dst)
        }
        try FileManager.default.copyItem(at: url, to: dst)
        return dst
    }

    func importCert(p12: URL, prov: URL?, password: String) throws -> LocalCert {
        let uid = UUID().uuidString
        let dstP12 = try copy(p12, ext: "p12", uid: uid)
        let info = try Self.parseP12(dstP12, password: password)

        var dstProv = ""
        var bundleId = ""
        var team = info.teamId
        var expire = info.expireAt
        var devices = 0
        var name = info.name
        var prof = ProvisionInfo()

        if let prov {
            let dst = try copy(prov, ext: "mobileprovision", uid: uid)
            dstProv = "Certs/\(uid).mobileprovision"
            let meta = try Self.parseProvision(dst)
            prof = meta
            bundleId = meta.bundleId
            if !meta.teamId.isEmpty { team = meta.teamId }
            if !meta.expireAt.isEmpty { expire = meta.expireAt }
            devices = meta.devices
            if name.isEmpty { name = meta.name }
        }

        // 判重只认 p12 内容：
        // 以前按 team+bundleId+expireAt+name 判重，同一本证书的第二份描述文件、
        // 或者同名同团队同到期的另一本证书，都会被当成「已存在」直接丢掉 —— 这就是 UDID 明明有 2 本却只拉到 1 本的原因。
        let newP12Data = (try? Data(contentsOf: dstP12)) ?? Data()
        var sameP12: LocalCert?
        if !newP12Data.isEmpty {
            for it in items where it.hasP12 {
                let old = (try? Data(contentsOf: URL(fileURLWithPath: it.p12Resolved))) ?? Data()
                if !old.isEmpty && old == newP12Data { sameP12 = it; break }
            }
        }
        if let existing = sameP12 {
            try? FileManager.default.removeItem(at: dstP12)
            let moved = dir.appendingPathComponent("\(uid).mobileprovision")
            var knownUuids: [String] = []
            for p in profileCandidates(existing) {
                if let m = try? Self.parseProvision(URL(fileURLWithPath: p)), !m.uuid.isEmpty {
                    knownUuids.append(m.uuid)
                }
            }
            if !prof.uuid.isEmpty, !knownUuids.contains(prof.uuid), FileManager.default.fileExists(atPath: moved.path) {
                // 同一本证书的另一份描述文件：挂到同一张卡片下，签名时按包 id 挑
                _ = try? attachProfile(moved, to: existing)
                InstallLog.shared.add("证书 \(existing.name)：同一本证书，新增一份描述文件 AppID=\(prof.appId)")
            } else {
                InstallLog.shared.add("证书 \(existing.name)：同一本证书同一份描述文件，已存在")
            }
            try? FileManager.default.removeItem(at: moved)
            return items.first(where: { $0.id == existing.id }) ?? existing
        }

        let cert = LocalCert(id: uid, name: name.isEmpty ? "本地证书" : name,
                             p12Path: "Certs/\(uid).p12", provPath: dstProv,
                             password: password, bundleId: bundleId, teamId: team,
                             expireAt: expire, deviceCount: devices,
                             certType: Self.typeText(allDevices: prof.allDevices, devices: devices, canDebug: prof.canDebug),
                             teamName: prof.teamName,
                             notBefore: info.notBefore,
                             serialNumber: info.serial,
                             allDevices: prof.allDevices,
                             canDebug: prof.canDebug,
                             entitlements: prof.entitlements.isEmpty ? nil : prof.entitlements,
                             profileUuid: prof.uuid,
                             createdProfileAt: prof.created)
        items.insert(cert, at: 0)
        save()
        return cert
    }

    /// 服务器「刷新拉取」下来的证书（base64）直接落盘入库；同一本已存在会复用
    @discardableResult
    func importPulled(_ c: PulledCert) throws -> LocalCert? {
        guard let p12Data = Data(base64Encoded: c.p12, options: .ignoreUnknownCharacters),
              let mpData = Data(base64Encoded: c.mobileprovision, options: .ignoreUnknownCharacters),
              !p12Data.isEmpty else {
            return nil
        }
        let uid = UUID().uuidString
        let tmpP12 = FileManager.default.temporaryDirectory.appendingPathComponent("\(uid).p12")
        let tmpMp = FileManager.default.temporaryDirectory.appendingPathComponent("\(uid).mobileprovision")
        try p12Data.write(to: tmpP12)
        try mpData.write(to: tmpMp)
        defer {
            try? FileManager.default.removeItem(at: tmpP12)
            try? FileManager.default.removeItem(at: tmpMp)
        }
        return try importCert(p12: tmpP12, prov: tmpMp, password: c.password.isEmpty ? "1" : c.password)
    }

    /// 从 base64 描述文件里读出 AppID（只用于日志诊断）
    static func provisionAppId(base64: String) -> String {
        guard let d = Data(base64Encoded: base64, options: .ignoreUnknownCharacters), !d.isEmpty else { return "" }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("peek-\(UUID().uuidString).mobileprovision")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do { try d.write(to: tmp) } catch { return "" }
        return (try? parseProvision(tmp))?.appId ?? ""
    }

    /// 证书类型：企业 / 开发 / 设备授权 / 发布
    static func typeText(allDevices: Bool, devices: Int, canDebug: Bool) -> String {
        if allDevices { return "企业证书（不限设备）" }
        if devices > 0 { return canDebug ? "开发证书（设备授权）" : "Ad Hoc 证书" }
        return "发布证书（App Store）"
    }

    /// 给已有证书补/换描述文件。同一本证书的多份描述文件全部保留，签名时按包 id 挑最合适的那份。
    @discardableResult
    func attachProfile(_ url: URL, to cert: LocalCert) throws -> LocalCert {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // 先拷到临时位置解析出 UUID，再按 UUID 落盘，避免同名覆盖
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("prov-\(UUID().uuidString).mobileprovision")
        try? FileManager.default.removeItem(at: tmp)
        try FileManager.default.copyItem(at: url, to: tmp)
        let meta = try Self.parseProvision(tmp)
        let tag = meta.uuid.isEmpty ? UUID().uuidString : meta.uuid
        let rel = "Certs/\(cert.id)-\(tag).mobileprovision"
        let dst = dir.appendingPathComponent("\(cert.id)-\(tag).mobileprovision")
        if FileManager.default.fileExists(atPath: dst.path) {
            try FileManager.default.removeItem(at: dst)
        }
        try FileManager.default.moveItem(at: tmp, to: dst)

        var c = cert
        // 旧的主描述文件也收进候选，别丢
        var extras = c.extraProvPaths ?? []
        if !c.provPath.isEmpty, c.provPath != rel, !extras.contains(c.provPath) {
            extras.append(c.provPath)
        }
        extras.removeAll { $0 == rel }
        c.extraProvPaths = extras.isEmpty ? nil : extras
        c.provPath = rel
        c.bundleId = meta.bundleId
        if !meta.teamId.isEmpty { c.teamId = meta.teamId }
        if !meta.expireAt.isEmpty { c.expireAt = meta.expireAt }
        c.deviceCount = meta.devices
        c.allDevices = meta.allDevices
        c.canDebug = meta.canDebug
        c.entitlements = meta.entitlements.isEmpty ? nil : meta.entitlements
        c.profileUuid = meta.uuid
        c.createdProfileAt = meta.created
        if !meta.teamName.isEmpty { c.teamName = meta.teamName }
        c.certType = Self.typeText(allDevices: meta.allDevices, devices: meta.devices, canDebug: meta.canDebug)
        if let idx = items.firstIndex(where: { $0.id == cert.id }) {
            items[idx] = c
            save()
        }
        return c
    }

    /// 这本证书下所有可用的描述文件（主那份排在最前），已解析成当前容器的绝对路径。
    func profileCandidates(_ c: LocalCert) -> [String] {
        var rels: [String] = []
        if !c.provPath.isEmpty { rels.append(c.provPath) }
        for p in c.extraProvPaths ?? [] where !p.isEmpty && !rels.contains(p) { rels.append(p) }
        var out: [String] = []
        for r in rels {
            let abs = Self.resolve(r)
            if !abs.isEmpty, !out.contains(abs) { out.append(abs) }
        }
        return out
    }

    /// 按包 Bundle ID 挑描述文件：精确绑定 > 前缀通配 > 全通配 > 主那份兜底。
    /// 返回选中的绝对路径；候选为空时返回空串。
    func bestProfile(_ c: LocalCert, bundleId: String) -> (path: String, appId: String, name: String, how: String, total: Int) {
        let cands = profileCandidates(c)
        guard !cands.isEmpty else { return (path: "", appId: "", name: "", how: "无", total: 0) }
        var fallback = (path: cands[0], appId: "", name: "", how: "兜底（主描述文件）")
        var best: (path: String, appId: String, name: String, how: String)?
        var bestRank = 99
        for p in cands {
            guard let m = try? Self.parseProvision(URL(fileURLWithPath: p)) else { continue }
            let appId = m.appId
            if fallback.appId.isEmpty {
                fallback = (path: p, appId: appId, name: m.name, how: "兜底（主描述文件）")
            }
            guard !appId.isEmpty else { continue }
            let body = appId.split(separator: ".").dropFirst().joined(separator: ".")
            var rank = 99
            var how = ""
            if body == "*" {
                rank = 3; how = "全通配"
            } else if body.hasSuffix("*") {
                let prefix = String(body.dropLast())
                if !bundleId.isEmpty, bundleId.hasPrefix(prefix) { rank = 2; how = "前缀通配" }
            } else if !bundleId.isEmpty, body == bundleId {
                rank = 1; how = "精确绑定"
            }
            if rank < bestRank {
                bestRank = rank
                best = (path: p, appId: appId, name: m.name, how: how)
            }
        }
        if let b = best {
            return (path: b.path, appId: b.appId, name: b.name, how: b.how, total: cands.count)
        }
        return (path: fallback.path, appId: fallback.appId, name: fallback.name, how: fallback.how, total: cands.count)
    }

    func remove(_ c: LocalCert) {
        let p12 = c.p12Resolved.isEmpty
            ? dir.appendingPathComponent("\(c.id).p12").path
            : c.p12Resolved
        try? FileManager.default.removeItem(atPath: p12)
        for p in profileCandidates(c) { try? FileManager.default.removeItem(atPath: p) }
        try? FileManager.default.removeItem(atPath: dir.appendingPathComponent("\(c.id).mobileprovision").path)
        items.removeAll { $0.id == c.id }
        save()
    }

    /// 从回收站恢复
    func restore(_ c: LocalCert) {
        if !items.contains(where: { $0.id == c.id }) {
            items.append(c)
            save()
        }
    }

    // MARK: 解析

    struct P12Info {
        var name: String
        var teamId: String
        var expireAt: String
        var notBefore: String = ""
        var serial: String = ""
        var country: String = ""
        var notBeforeDate: Date?
        var notAfterDate: Date?
    }

    /// 证书里的国家代码（C=US 这种），取第一条
    static func certCountry(_ cert: SecCertificate) -> String {
        let b = [UInt8](SecCertificateCopyData(cert) as Data)
        let oid: [UInt8] = [0x06, 0x03, 0x55, 0x04, 0x06]   // 2.5.4.6 countryName
        guard b.count > oid.count else { return "" }
        var i = 0
        while i + oid.count < b.count {
            if Array(b[i..<(i + oid.count)]) == oid {
                var j = i + oid.count
                let tag = b[j]; j += 1
                var len = Int(b[j]); j += 1
                if len & 0x80 != 0 {
                    let n = len & 0x7f
                    guard n > 0, n <= 2, j + n < b.count else { return "" }
                    len = 0
                    for _ in 0..<n { len = (len << 8) | Int(b[j]); j += 1 }
                }
                if (tag == 0x13 || tag == 0x0C), j + len <= b.count,
                   let s = String(bytes: b[j..<(j + len)], encoding: .utf8), !s.isEmpty {
                    return s
                }
            }
            i += 1
        }
        return ""
    }

    struct DERTLV {
        var tag: UInt8
        var start: Int
        var end: Int
        var next: Int
    }

    /// 极简 DER 读取：SecCertificateCopyValues 只在 macOS 有，iOS 上只能自己读证书 DER
    static func derNext(_ b: [UInt8], _ idx: inout Int) -> DERTLV? {
        guard idx + 2 <= b.count else { return nil }
        let tag = b[idx]; idx += 1
        var len = Int(b[idx]); idx += 1
        if len & 0x80 != 0 {
            let n = len & 0x7f
            guard n > 0, n <= 4, idx + n <= b.count else { return nil }
            len = 0
            for _ in 0..<n { len = (len << 8) | Int(b[idx]); idx += 1 }
        }
        guard len >= 0, idx + len <= b.count else { return nil }
        let t = DERTLV(tag: tag, start: idx, end: idx + len, next: idx + len)
        idx = idx + len
        return t
    }

    static func derTime(_ b: [UInt8], _ t: DERTLV) -> Date? {
        guard let s = String(bytes: b[t.start..<t.end], encoding: .ascii) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        switch t.tag {
        case 0x17: f.dateFormat = "yyMMddHHmmss'Z'"      // UTCTime
        case 0x18: f.dateFormat = "yyyyMMddHHmmss'Z'"    // GeneralizedTime
        default: return nil
        }
        return f.date(from: s)
    }

    /// 从 X.509 DER 里取序列号、生效时间、到期时间
    static func certificateMeta(_ cert: SecCertificate) -> (serial: String, notBefore: Date?, notAfter: Date?) {
        let b = [UInt8](SecCertificateCopyData(cert) as Data)
        var i = 0
        guard let outer = derNext(b, &i) else { return ("", nil, nil) }
        var j = outer.start
        guard let tbs = derNext(b, &j) else { return ("", nil, nil) }
        var k = tbs.start
        guard let first = derNext(b, &k) else { return ("", nil, nil) }
        let serialTLV: DERTLV
        if first.tag == 0xA0 {
            guard let sn = derNext(b, &k) else { return ("", nil, nil) }
            serialTLV = sn
        } else {
            serialTLV = first
        }
        var serial = b[serialTLV.start..<serialTLV.end].map { String(format: "%02X", $0) }.joined()
        while serial.count > 2, serial.hasPrefix("00") { serial.removeFirst(2) }

        _ = derNext(b, &k)              // signature algorithm
        _ = derNext(b, &k)              // issuer
        guard let validity = derNext(b, &k) else { return (serial, nil, nil) }
        var v = validity.start
        guard let nb = derNext(b, &v), let na = derNext(b, &v) else { return (serial, nil, nil) }
        return (serial, derTime(b, nb), derTime(b, na))
    }

    static func parseP12(_ url: URL, password: String) throws -> P12Info {
        var data = try Data(contentsOf: url)
        var items: CFArray?
        let opts = [kSecImportExportPassphrase as String: password]
        var status = SecPKCS12Import(data as CFData, opts as CFDictionary, &items)

        // iOS 15 的 SecPKCS12Import 不认 AES-256 / PBES2 的 p12（证书站导出的就是这种），
        // 先用自带 OpenSSL 转成旧版 3DES，再重新导入。
        if status != errSecSuccess {
            let legacy = FileManager.default.temporaryDirectory
                .appendingPathComponent("legacy-\(UUID().uuidString).p12")
            if yxq_p12_to_legacy(url.path, legacy.path, password) == 0,
               let converted = try? Data(contentsOf: legacy) {
                data = converted
                items = nil
                status = SecPKCS12Import(data as CFData, opts as CFDictionary, &items)
            }
            try? FileManager.default.removeItem(at: legacy)
        }

        guard status == errSecSuccess,
              let arr = items as? [[String: Any]],
              let first = arr.first,
              let idAny = first[kSecImportItemIdentity as String] else {
            throw LocalSignError.badPassword
        }
        let identity = idAny as! SecIdentity
        var certRef: SecCertificate?
        SecIdentityCopyCertificate(identity, &certRef)
        guard let cert = certRef else { return P12Info(name: "本地证书", teamId: "", expireAt: "") }

        var name = SecCertificateCopySubjectSummary(cert) as String? ?? "本地证书"
        var team = ""
        if let l = name.lastIndex(of: "("), let r = name.lastIndex(of: ")"), l < r {
            team = String(name[name.index(after: l)..<r])
        }
        var expire = ""
        var notBefore = ""
        var serial = ""
        let meta = certificateMeta(cert)
        if let d = meta.notAfter { expire = shortDateString(d) }
        if let d = meta.notBefore { notBefore = shortDateString(d) }
        serial = meta.serial

        if name.isEmpty { name = "本地证书" }
        return P12Info(name: name, teamId: team, expireAt: expire, notBefore: notBefore, serial: serial,
                       country: certCountry(cert),
                       notBeforeDate: meta.notBefore, notAfterDate: meta.notAfter)
    }

    struct ProvisionInfo {
        var name = ""
        var bundleId = ""
        var teamId = ""
        var teamName = ""
        var expireAt = ""
        var created = ""
        var devices = 0
        var allDevices = false
        var canDebug = false
        var uuid = ""
        var appId = ""
        var entitlements: [String] = []
        var deviceList: [String] = []
        var expireDate: Date?
        var createdDate: Date?
    }

    /// 把 Entitlements 翻成人能看懂的权限清单
    static func entitlementLines(_ ent: [String: Any]) -> [String] {
        let labels: [String: String] = [
            "application-identifier": "应用标识",
            "com.apple.developer.team-identifier": "团队标识",
            "aps-environment": "推送环境",
            "get-task-allow": "可调试",
            "keychain-access-groups": "钥匙串组",
            "com.apple.developer.associated-domains": "关联域名",
            "com.apple.security.application-groups": "App 组",
            "com.apple.developer.icloud-container-identifiers": "iCloud 容器",
            "com.apple.developer.icloud-services": "iCloud 服务",
            "com.apple.developer.in-app-payments": "Apple Pay 商户",
            "com.apple.developer.applesignin": "Sign in with Apple",
            "com.apple.developer.healthkit": "HealthKit",
            "com.apple.developer.homekit": "HomeKit",
            "com.apple.developer.networking.networkextension": "网络扩展",
            "com.apple.developer.usernotifications.communication": "通信通知",
            "com.apple.developer.siri": "Siri",
            "beta-reports-active": "TestFlight 上报",
            "com.apple.developer.devicecheck.appattest-environment": "App Attest",
        ]
        var out: [String] = []
        for (key, value) in ent.sorted(by: { $0.key < $1.key }) {
            let label = labels[key] ?? key
            if let arr = value as? [Any] {
                let preview = arr.prefix(2).map { "\($0)" }.joined(separator: "、")
                var line = "\(label)：\(arr.count) 项"
                if !preview.isEmpty { line += "（\(preview)\(arr.count > 2 ? "…" : "")）" }
                out.append(line)
            } else if let b = value as? Bool {
                out.append("\(label)：\(b ? "是" : "否")")
            } else {
                out.append("\(label)：\(value)")
            }
        }
        return out
    }

    static func parseProvision(_ url: URL) throws -> ProvisionInfo {
        let data = try Data(contentsOf: url)
        let open = "<?xml".data(using: .utf8)!
        let close = "</plist>".data(using: .utf8)!
        guard let s = data.range(of: open),
              let e = data.range(of: close),
              s.lowerBound < e.upperBound else {
            throw LocalSignError.badProfile
        }
        // 必须把 </plist> 一起截进去，否则 PropertyListSerialization 会认为 XML 不完整
        let sub = data.subdata(in: s.lowerBound..<e.upperBound)
        guard let dict = try PropertyListSerialization.propertyList(from: sub, options: [], format: nil) as? [String: Any] else {
            throw LocalSignError.badProfile
        }
        var info = ProvisionInfo()
        info.name = dict["Name"] as? String ?? ""
        info.teamId = (dict["TeamIdentifier"] as? [String])?.first ?? ""
        info.teamName = dict["TeamName"] as? String ?? ""
        info.uuid = dict["UUID"] as? String ?? ""
        if let d = dict["ExpirationDate"] as? Date { info.expireAt = shortDateString(d); info.expireDate = d }
        if let d = dict["CreationDate"] as? Date { info.created = shortDateString(d); info.createdDate = d }
        let devices = dict["ProvisionedDevices"] as? [String] ?? []
        info.devices = devices.count
        info.deviceList = devices
        info.allDevices = dict["ProvisionsAllDevices"] as? Bool ?? false
        let ent = dict["Entitlements"] as? [String: Any] ?? [:]
        info.appId = ent["application-identifier"] as? String ?? ""
        if let dot = info.appId.firstIndex(of: ".") {
            info.bundleId = String(info.appId[info.appId.index(after: dot)...])
        }
        info.canDebug = (ent["get-task-allow"] as? Bool) ?? false
        info.entitlements = entitlementLines(ent)
        return info
    }

    // MARK: - 上传证书检测（只读不落地）

    struct CertInspection {
        var country = ""
        var teamId = ""
        var commonName = ""
        var certCreated = ""
        var certExpire = ""
        var certValid = false
        var profileName = ""
        var profileUuid = ""
        var teamName = ""
        var appId = ""
        var profileCreated = ""
        var profileExpire = ""
        var devices: [String] = []
        var entitlements: [String] = []
        var allDevices = false
        var bundleId = ""
    }

    /// 直接解析用户选中的 p12 / mobileprovision，不复制、不入库
    static func inspect(p12: URL, password: String, prov: URL?) throws -> CertInspection {
        let scoped = p12.startAccessingSecurityScopedResource()
        defer { if scoped { p12.stopAccessingSecurityScopedResource() } }

        let info = try parseP12(p12, password: password)
        var r = CertInspection()
        r.country = info.country
        r.teamId = info.teamId
        r.commonName = info.name
        if let d = info.notBeforeDate { r.certCreated = fullDateString(d) }
        if let d = info.notAfterDate {
            r.certExpire = fullDateString(d)
            r.certValid = d > Date()
        }

        if let prov {
            let q = prov.startAccessingSecurityScopedResource()
            defer { if q { prov.stopAccessingSecurityScopedResource() } }
            let meta = try parseProvision(prov)
            r.profileName = meta.name
            r.profileUuid = meta.uuid
            r.teamName = meta.teamName
            r.appId = meta.appId
            r.bundleId = meta.bundleId
            r.allDevices = meta.allDevices
            r.devices = meta.deviceList
            r.entitlements = meta.entitlements
            if let d = meta.createdDate { r.profileCreated = fullDateString(d) }
            if let d = meta.expireDate { r.profileExpire = fullDateString(d) }
            if r.teamId.isEmpty { r.teamId = meta.teamId }
            if r.certExpire.isEmpty {
                r.certExpire = meta.expireAt
                r.certValid = (meta.expireDate ?? Date()) > Date()
            }
        }
        return r
    }
}

func fullDateString(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f.string(from: d)
}

func shortDateString(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

// MARK: - 本地签名器

struct LocalSignResult {
    let ipa: URL
    let bundleId: String
    let version: String
    let name: String
}

/// 注入插件放哪里
enum InjectDir: String, CaseIterable, Identifiable {
    case appRoot = "/"
    case frameworks = "Frameworks/"
    var id: String { rawValue }
    var folder: String { self == .appRoot ? "" : "Frameworks" }
}

/// dylib 的 LC_LOAD_DYLIB 路径写法
enum InjectPathMode: String, CaseIterable, Identifiable {
    case executable = "@executable"
    case loader = "@loader"
    case rpath = "@rpath"
    var id: String { rawValue }
}

/// 签名前可调的全部设置
struct SignOptions {
    var displayName = ""
    var bundleId = ""
    var version = ""
    var minOS = ""
    var iconPath = ""

    var enableDocs = false
    var removePlugins = false
    var removeWatch = false
    var removeUISupported = false
    /// 「按证书适配」：把包调整成当前描述文件真正能装的形态（标识对齐 + 删扩展/Watch/设备限制）。
    /// 默认关闭；关闭时完全保留原包 Bundle ID。
    var adaptToProfile = false
    /// 「保留原包名」：即使描述文件绑定固定 AppID，也不改包名——
    /// 签名里写入描述文件自带的 entitlements（application-identifier 就是描述文件那个），
    /// Info.plist 的 CFBundleIdentifier 保持原样。这样多个 App 各用各的包名，不会互相覆盖。
    /// 默认开启；关掉则退回「把包名改成描述文件 AppID」的老做法。
    var keepOriginalId = true
    var ipadFullScreen = false
    var removeURLTypes = false
    var removeProvision = false
    /// 删除包内已有 Frameworks 目录（常用于清掉旧的第三方框架，再重新注入）
    var removeFrameworks = false
    /// 修复白图标：补齐 AppIcon 文件名与 Info.plist 里的图标声明
    var fixWhiteIcon = false
    /// 清理已知越狱依赖文件（CydiaSubstrate / ElleKit / libhooker 等）
    var cleanJailbreak = false
    var multiOpen = false
    /// 只改 Info.plist / 图标 / 插件，不做重签名
    var modifyOnly = false

    var weakInject = false
    var injectPath: InjectPathMode = .rpath
    var injectDir: InjectDir = .frameworks
    var injectFiles: [String] = []
    /// 签名时按相对路径移除包内已有插件（原生列表里点 X 标记）
    var removedNativePlugins: Set<String> = []
    /// 同时从 Mach-O Load Command 里摘掉的 install name（避免文件删了、主程序还去找）
    var removedInstallNames: [String] = []

    /// 1 = 速度快，9 = 体积小
    var zipLevel = 9

    /// dylib 的 LC_LOAD_DYLIB 写法；@rpath 模式文件仍按 injectDir 放置
    func installName(_ name: String) -> String {
        let folder = injectDir == .appRoot ? "" : "Frameworks/"
        switch injectPath {
        case .executable: return "@executable_path/\(folder)\(name)"
        case .loader:     return "@loader_path/\(folder)\(name)"
        case .rpath:      return "@rpath/\(name)"
        }
    }

    /// framework 必须放在 Frameworks/，只切换路径前缀
    func frameworkInstallName(_ framework: String, binary: String) -> String {
        switch injectPath {
        case .executable: return "@executable_path/Frameworks/\(framework)/\(binary)"
        case .loader:     return "@loader_path/Frameworks/\(framework)/\(binary)"
        case .rpath:      return "@rpath/\(framework)/\(binary)"
        }
    }
}

final class IconPathBox: @unchecked Sendable {
    var path: String?
}

struct BundlePlugin: Identifiable, Hashable {
    let name: String
    let kind: String
    let path: String
    /// 相对 .app 的路径，例如 Frameworks/XXX.framework、PlugIns/XXX.appex
    let relPath: String
    var dependencies: [String] = []
    var installName: String = ""
    var id: String { relPath }

    var displayDependencies: [String] {
        var seen = Set<String>()
        return dependencies.compactMap { raw in
            let short = MachOInfo.shortName(raw)
            let lower = raw.lowercased()
            if lower.hasPrefix("/usr/lib/") || lower.hasPrefix("/system/library/") ||
                lower.hasPrefix("@rpath/libswift") || lower.hasPrefix("@executable_path/frameworks/libswift") {
                return nil
            }
            let base = short.lowercased()
            if base.hasPrefix("libswift") || base == "libobjc" || base == "libsystem" ||
                base.hasPrefix("libc++") || base.hasPrefix("libz.") || base.hasPrefix("libsqlite") ||
                base.hasPrefix("libxml") || base.hasPrefix("libembedded") || base.hasPrefix("libllvm") ||
                base.hasPrefix("libclang") {
                return nil
            }
            if !installName.isEmpty, raw == installName { return nil }
            return seen.insert(short).inserted ? short : nil
        }
    }
}

/// 解包工作区：导入 IPA / 下载 IPA 完成时就解包好放在这里，签名、改包都直接复用，
/// 不再每次点签名才现场解压（轻松签、LC 都是这个工作区模型）。
enum WorkspaceCache {
    /// 1.7.0 修了解包丢权限 / 丢符号链接；1.8.2 起预检不再删 SC_Info / META-INF，
    /// 旧工作区里的包已经被删过，换命名空间让它们全部失效，顺手把旧目录删掉腾空间。
    static var root: URL {
        let c = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for name in ["yxq-ws", "yxq-ws2", "yxq-ws3"] {
            let old = c.appendingPathComponent(name, isDirectory: true)
            if FileManager.default.fileExists(atPath: old.path) {
                try? FileManager.default.removeItem(at: old)
            }
        }
        // 1.9.4：解包目录搬到 Documents/Extracted，用户在「文件 → 解压的应用」里能直接进去翻包内文件。
        // 放 Caches 会被系统随时清掉，也看不见；签名仍然用同一套 key/readyDir/prepare，链路不变。
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Extracted", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 解包目录里给这个 IPA 用的文件夹名：应用名 + 短哈希，用户在文件页看到的是可读名字
    static func dirName(for ipa: URL) -> String {
        let k = key(for: ipa)
        let meta = ipa.deletingPathExtension().appendingPathExtension("json")
        var name = ""
        if let d = try? Data(contentsOf: meta),
           let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            name = (m["name"] as? String) ?? ""
        }
        if name.isEmpty { name = ipa.deletingPathExtension().lastPathComponent }
        let safe = String(name.map { "/\\:*?\"<>|".contains($0) ? Character("_") : $0 })
        let trimmed = String(safe.prefix(40)).trimmingCharacters(in: .whitespaces)
        return (trimmed.isEmpty ? "App" : trimmed) + "-" + String(k.prefix(8))
    }

    static func key(for ipa: URL) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: ipa.path)
        let size = (a?[.size] as? NSNumber)?.int64Value ?? 0
        let ts = Int((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        var h: UInt64 = 1469598103934665603
        for b in "\(ipa.lastPathComponent)|\(size)|\(ts)".utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 16)
    }

    /// 已经解好的工作区（Payload 在才算成功）
    static func readyDir(for ipa: URL) -> URL? {
        let d = root.appendingPathComponent(dirName(for: ipa))
        return FileManager.default.fileExists(atPath: d.appendingPathComponent("Payload").path) ? d : nil
    }

    /// 解包成工作区，返回是否成功；空间不够或包结构异常会自行清理掉半成品
    @discardableResult
    static func prepare(_ ipa: URL) -> Bool {
        if readyDir(for: ipa) != nil { return true }
        let d = root.appendingPathComponent(dirName(for: ipa))
        try? FileManager.default.removeItem(at: d)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        guard yxq_unzip(ipa.path, d.path) == 0 else {
            try? FileManager.default.removeItem(at: d)
            return false
        }
        let payload = d.appendingPathComponent("Payload")
        let apps = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil)) ?? []
        guard apps.contains(where: { $0.pathExtension.lowercased() == "app" }) else {
            try? FileManager.default.removeItem(at: d)
            return false
        }
        return true
    }

    static func clear(_ ipa: URL) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(dirName(for: ipa)))
    }

    /// 签名会改写工作区内容，签完清掉后在后台重新解一份，
    /// 「文件 → 解压的应用」里始终能看到干净的原包内容。
    static func refreshInBackground(_ ipa: URL) {
        guard FileManager.default.fileExists(atPath: ipa.path) else { return }
        Task.detached(priority: .utility) {
            _ = prepare(ipa)
        }
    }
}
final class LocalSigner {
    static let shared = LocalSigner()

    /// zsign 静态库已经编进这个包，引擎常驻可用
    static var engineReady: Bool { true }

    func sign(ipa: URL,
              cert: LocalCert?,
              options: SignOptions) async throws -> LocalSignResult {
        var options = options
        let p12 = cert?.p12Resolved ?? ""
        var prov = cert?.provResolved ?? ""
        let password = cert?.password ?? ""
        let certBundle = cert?.bundleId ?? ""

        // 同一本证书可能绑了多份描述文件（通配的 / 绑定具体 id 的）。
        // 按包的 Bundle ID 挑最合适的那份，别死抱着主那份 —— 之前只存一份，通配那份被覆盖掉了。
        var pickedAppId = ""
        if let c = cert, !options.modifyOnly {
            let pick = await LocalCertStore.shared.bestProfile(c, bundleId: options.bundleId)
            if !pick.path.isEmpty {
                prov = pick.path
                pickedAppId = pick.appId
                InstallLog.shared.add("描述文件候选 \(pick.total) 份 · 选中「\(pick.name.isEmpty ? "未命名" : pick.name)」AppID=\(pick.appId) · \(pick.how)")
            }
        }

        // 「按证书适配」：用户主动打开时，把包调整成这本证书真正能装的形态。
        // 描述文件只授权一个标识时，主程序 id 必须等于它，扩展（PlugIns）签不了只能删——
        // 这是 iOS 的硬规则，不是选项。默认关闭，不打开就完全保留原包 id。
        // 开关存在 UserDefaults，一键安装和签名面板两条路都认，避免面板设置传不到快捷安装。
        let origBid = options.bundleId
        // 1.8.9：这四个开关已从签名面板移除，行为固定在已实测通过的形态——
        // 不按证书适配、保留原包名、不删扩展、不删 Watch。这里同时清掉历史遗留的
        // UserDefaults 值，避免旧版本手动打开过的开关在新版本里悄悄生效、改变签名结果。
        UserDefaults.standard.removeObject(forKey: "yxq.adaptToProfile")
        UserDefaults.standard.removeObject(forKey: "yxq.forceKeepOriginalId")
        options.adaptToProfile = false
        options.removePlugins = false
        options.removeWatch = false
        let adaptOn = false
        // 「保留原包名」默认开。实测证据：LC 用同一本证书签出来的小红书，包名 com.xingin.discover 一个字没改，
        // 签名里的 application-identifier 仍是 5D8JLV25B6.app.parsnip6330.badger9708，两者不一致照样能装。
        // 所以默认不改包名（多个 App 各自包名不变、不互相覆盖）；只有显式打开「按证书适配」才把包名改成描述文件的 AppID。
        let forceKeep = UserDefaults.standard.bool(forKey: "yxq.forceKeepOriginalId")
        let provBody = pickedAppId.split(separator: ".").dropFirst().joined(separator: ".")
        let provWildcard = provBody.contains("*")
        let origId = options.bundleId
        let keepOrig = options.modifyOnly ? false : (!adaptOn || forceKeep)
        if !options.modifyOnly {
            InstallLog.shared.add("按证书适配：\(adaptOn ? "开" : "关")")
            if keepOrig {
                InstallLog.shared.add("保留原包名：开（包 id 保持 \(origId.isEmpty ? "原样" : origId)，签名标识用描述文件的 \(pickedAppId)）")
            } else {
                InstallLog.shared.add("保留原包名：关（按证书适配已开，包名会改成描述文件的 AppID）")
            }
        }
        if !options.modifyOnly, !keepOrig, !provBody.isEmpty, !provWildcard {
            if options.bundleId != provBody {
                InstallLog.shared.add("包名对齐：\(options.bundleId.isEmpty ? "原包 id" : options.bundleId) → \(provBody)")
                options.bundleId = provBody
            }
            options.removePlugins = true
            options.removeWatch = true
            options.removeUISupported = true
        }
        // 机型白名单必须清掉，和「按证书适配」无关。
        // App Store 按机型瘦身下来的 IPA 会带 UISupportedDevices，里面只列 dump 那台机的机型；
        // 换一台手机装，系统在下载完校验阶段直接拒。LC 用同一本证书签出来能装的包里，这个键已经被删掉了。
        // 1.7.0 开着适配（顺手清了这个键）能装，1.8.0 关着适配（没清）装不上 —— 差别很可能就在这里。
        if !options.modifyOnly, !options.removeUISupported {
            options.removeUISupported = true
            InstallLog.shared.add("机型限制：已强制移除 UISupportedDevices（与 LC 能装的包一致）")
        }
        if adaptOn, !options.modifyOnly, !pickedAppId.isEmpty {
            let body = provBody
            if body.contains("*") {
                options.removeWatch = true
                options.removeUISupported = true
                InstallLog.shared.add("按证书适配：描述文件是通配 \(pickedAppId)，保留原包 id，只清 Watch 与设备限制")
            } else if !body.isEmpty, keepOrig {
                options.removeUISupported = true
                InstallLog.shared.add("按证书适配：描述文件绑定 \(pickedAppId)；保留原包名，签名标识按描述文件写，扩展与 Watch 不动")
            } else if !body.isEmpty {
                InstallLog.shared.add("按证书适配：已开启 删除Plugins / 删除Watch / 移除设备限制（描述文件只授权这一个标识，扩展签不出来）")
            }
        }

        if !options.modifyOnly {
            guard cert != nil else { throw LocalSignError.noCert }
            guard !p12.isEmpty else { throw LocalSignError.noCert }
            guard !prov.isEmpty else { throw LocalSignError.badProfile }
        }

        let fm = FileManager.default
        let signedDir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Signed", isDirectory: true)
        try? fm.createDirectory(at: signedDir, withIntermediateDirectories: true)

        let stamp = Int(Date().timeIntervalSince1970)
        let baseName = options.displayName.isEmpty ? ipa.deletingPathExtension().lastPathComponent : options.displayName
        let suffix = options.modifyOnly ? "-修改" : ""
        let out = signedDir.appendingPathComponent("\(Self.safeName(baseName))-\(stamp)\(suffix).ipa")
        let work = fm.temporaryDirectory.appendingPathComponent("sign-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let log = work.appendingPathComponent("zsign.log")
        var unpack = work.appendingPathComponent("unpack")
        // 导入 / 下载时已经解包过，直接复用工作区，签名阶段不再现场解压
        let usingWorkspace = WorkspaceCache.readyDir(for: ipa)
        if let ws = usingWorkspace { unpack = ws }

        var bidText = options.bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        // 描述文件如果绑定了具体 App ID（不是通配），包的 Bundle ID 必须跟它一致，否则系统装完直接删
        var provAppIdText = ""
        // 不再把包的 Bundle ID 改成证书描述文件里的 AppID：轻松签、LC 都是保留原包 id 签的，
        // 强行改名会让小红书、抖音都变成同一个 id，艺祥签自己也会变名字。这里只记录两者的关系，便于排查。
        if !prov.isEmpty, let prof = try? await LocalCertStore.parseProvision(URL(fileURLWithPath: prov)) {
            provAppIdText = prof.appId
            if !prof.appId.isEmpty {
                let wildcard = prof.appId.contains("*")
                let suffix = prof.appId.split(separator: ".").dropFirst().joined(separator: ".")
                InstallLog.shared.add("描述文件 AppID=\(prof.appId)\(wildcard ? "（通配）" : "") · 包 id 保持原样")
                if !wildcard, !suffix.isEmpty, !bidText.isEmpty, bidText != suffix {
                    InstallLog.shared.add("说明：描述文件绑定 \(suffix)，包 id 是 \(bidText)，两者不同。LC 实测同样情况可以装，签名标识按描述文件写即可")
                }
            }
        }
        if options.multiOpen && !bidText.isEmpty { bidText += ".duokai" }

        // 1.9.0 曾在 iOS 15 上把包名强行改成描述文件的 AppID，理由是「固定 AppID 必须与包名一致」。
        // 这条判断是错的：实测 LC 签的小红书，描述文件绑定 5D8JLV25B6.app.parsnip6330.badger9708，
        // 包名仍是 com.xingin.discover，签名里的 application-identifier 也仍是描述文件那个，两者不一致照样能用。
        // 芒果签、轻松签同样是保留原包名签的。强行改名只会让同一本证书签的多个 App 互相覆盖，
        // 所以这里彻底撤掉，任何系统上都保留原包名，与已验证的主链路一致。
        let bid = bidText

        // 只有真的把包名改成描述文件 AppID 时才存在「一个包名名额」的问题：
        // 同一本证书签第二个 App 会顶掉第一个。保留原包名时各自 id 不同，不会互相覆盖。
        if !keepOrig, !provAppIdText.isEmpty, !provAppIdText.contains("*"), !bid.isEmpty {
            let slotKey = "yxq.slot.\(provAppIdText)"
            let nm = options.displayName.isEmpty ? ipa.deletingPathExtension().lastPathComponent : options.displayName
            if let old = UserDefaults.standard.string(forKey: slotKey), !old.isEmpty {
                let oldName = old.split(separator: "|").first.map(String.init) ?? old
                let oldBid = old.split(separator: "|").dropFirst().first.map(String.init) ?? ""
                if oldBid != origBid {
                    InstallLog.shared.add("包名名额：这本证书只授权 \(provAppIdText) 一个包名，已被「\(oldName)」占用；装「\(nm)」会顶掉它。要两个同时装，需要通配描述文件的证书，或另换一本证书。")
                }
            }
            UserDefaults.standard.set("\(nm)|\(origBid)", forKey: slotKey)
        }

        let iconBox = IconPathBox()
        let result: LocalSignResult = try await Task.detached(priority: .userInitiated) { () -> LocalSignResult in
            _ = yxq_log_to(log.path)
            defer { try? FileManager.default.removeItem(at: work) }

            if usingWorkspace == nil {
                guard yxq_unzip(ipa.path, unpack.path) == 0 else { throw LocalSignError.unzip }
            } else {
                InstallLog.shared.add("复用导入 / 下载时的解包工作区，签名不再解压")
            }

            let payload = unpack.appendingPathComponent("Payload")
            let apps = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil, options: [])) ?? []
            guard let app = apps.first(where: { $0.pathExtension.lowercased() == "app" }) else {
                throw LocalSignError.unzip
            }

            // 安装预检：未砸壳直接拦下；SC_Info / META-INF 先删掉，否则系统走 sinf 校验报 61
            try Self.preflight(app)

            // 先做包结构清理 / 图标 / Info.plist，再放插件并注入；两条路共用
            try Self.applyEdits(app, options: options, bundleId: bid)
            if !options.injectFiles.isEmpty {
                try Self.placePlugins(app, options: options)
            }

            if options.modifyOnly {
                // 只改包、不重签
                guard Self.pack(unpack, out, level: Int32(options.zipLevel)) else { throw LocalSignError.zip }
                let info = Self.readInfo(app)
                iconBox.path = Self.exportIcon(app: app, destDir: signedDir, key: stamp)
                if usingWorkspace != nil { WorkspaceCache.clear(ipa); WorkspaceCache.refreshInBackground(ipa) }
                return LocalSignResult(ipa: out,
                                       bundleId: info.bundleId.isEmpty ? certBundle : info.bundleId,
                                       version: info.version,
                                       name: info.name.isEmpty ? baseName : info.name)
            }

            // 真正签名（zsign 静态库在设备内跑）
            // 保留原包名时，描述文件不会被引擎自动写进包里（引擎只在「描述文件 AppID 以包 id 结尾」时写），
            // 必须在签名、生成 CodeResources 之前自己放好，否则系统校验「缺 embedded.mobileprovision」直接拒装。
            if keepOrig {
                let provBytes = (try? Data(contentsOf: URL(fileURLWithPath: prov))) ?? Data()
                var n = 0
                if !provBytes.isEmpty {
                    let fm2 = FileManager.default
                    if (try? provBytes.write(to: app.appendingPathComponent("embedded.mobileprovision"))) != nil { n += 1 }
                    if let en = fm2.enumerator(at: app, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                        for case let u as URL in en {
                            let ext = u.pathExtension.lowercased()
                            guard ext == "appex" || (ext == "app" && u.path != app.path) else { continue }
                            if (try? provBytes.write(to: u.appendingPathComponent("embedded.mobileprovision"))) != nil { n += 1 }
                        }
                    }
                }
                InstallLog.shared.add("保留原包名：已把描述文件写进 \(n) 个包（主程序 + 扩展），包 id 保持原样")
            }
            let removeNames = options.removedInstallNames.joined(separator: "\n")
            let code = yxq_sign(app.path,
                               p12, password, prov,
                               bid, options.displayName, options.version,
                               options.minOS, options.iconPath,
                               removeNames,
                               options.weakInject ? 1 : 0,
                               options.removePlugins ? 1 : 0,
                               options.removeWatch ? 1 : 0,
                               options.removeUISupported ? 1 : 0,
                               options.enableDocs ? 1 : 0,
                               keepOrig ? 0 : (options.removeProvision ? 1 : 0))
            // 签名引擎自己的输出以前只在失败时才看，成功时全丢了。
            // 现在无论成败都把末尾若干行记进运行日志，便于核对它到底签了哪些东西。
            let ztxt = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            if !ztxt.isEmpty {
                let zl = ztxt.split(separator: "\n").map { String($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                for line in zl.suffix(30) {
                    InstallLog.shared.add("zsign: " + String(line.prefix(220)))
                }
            }
            guard code == 0 else {
                throw LocalSignError.signFailed(Self.tail(ztxt))
            }

            // 签名自检：证书和描述文件到底有没有真的写进包里
            let provFile = app.appendingPathComponent("embedded.mobileprovision")
            let provData = (try? Data(contentsOf: provFile)) ?? Data()
            let csFile = app.appendingPathComponent("_CodeSignature/CodeResources")
            let team = cert?.teamId ?? ""
            let teamOK = !team.isEmpty && provData.range(of: Data(team.utf8)) != nil
            InstallLog.shared.add("签名自检：描述文件 \(provData.isEmpty ? "缺失" : "已写入 \(provData.count) 字节") · team \(team.isEmpty ? "无" : team)\(teamOK ? " 匹配" : " 不匹配") · CodeResources \(FileManager.default.fileExists(atPath: csFile.path) ? "已生成" : "缺失")")

            // 描述文件里到底有没有这台机器：不在名单内，系统一定拒装
            if let pm = try? await LocalCertStore.parseProvision(provFile) {
                let mine = (UserDefaults.standard.string(forKey: "yxq.udid") ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let list = pm.deviceList.map { $0.uppercased() }
                let inList = pm.allDevices || (!mine.isEmpty && list.contains(mine))
                InstallLog.shared.add("设备授权：描述文件 \(pm.allDevices ? "不限设备" : "\(list.count) 台") · 本机 \(mine.isEmpty ? "未取到 UDID" : mine) \(inList ? "在名单内" : "不在名单内")")
            }

            // 主程序代码签名里真正写进去的权限，系统校验的是这一份
            var exeName2 = app.lastPathComponent.replacingOccurrences(of: ".app", with: "")
            if let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
               let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
               let pl = any as? [String: Any],
               let e = pl["CFBundleExecutable"] as? String, !e.isEmpty {
                exeName2 = e
            }
            if let ent = Self.signedEntitlements(app.appendingPathComponent(exeName2)) {
                let aid = ent["application-identifier"] as? String ?? "无"
                let gta = (ent["get-task-allow"] as? Bool).map { $0 ? "true" : "false" } ?? "无"
                let tid = ent["com.apple.developer.team-identifier"] as? String ?? "无"
                InstallLog.shared.add("签名权限：application-identifier=\(aid) · team=\(tid) · get-task-allow=\(gta) · 共 \(ent.count) 项")
            } else {
                InstallLog.shared.add("签名权限：主程序里读不到代码签名 entitlements（异常）")
            }

            Self.auditSigned(app, exe: exeName2)

            guard Self.pack(unpack, out, level: Int32(options.zipLevel)) else { throw LocalSignError.zip }

            let info = Self.readInfo(app)
            // 产物结构检查：Payload 目录、_CodeSignature 有没有真的打进 zip
            let entryRaw = yxq_zip_list(out.path)
            let entries = entryRaw.split(separator: "\n")
            let names = entries.prefix(3).map { line -> String in
                let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                return String(parts.first ?? "")
            }
            let hasCS = entryRaw.contains("_CodeSignature/CodeResources")
            let outSize = ((try? FileManager.default.attributesOfItem(atPath: out.path))?[.size] as? NSNumber)?.intValue ?? 0
            InstallLog.shared.add("产物检查：\(entries.count) 个条目 · 起始 \(names.joined(separator: " | ")) · CodeResources \(hasCS ? "在包里" : "不在包里") · 包大小 \(ByteCountFormatter.string(fromByteCount: Int64(outSize), countStyle: .file))")
            // 一个条目都没有 = 打包失败，这种包递系统只会「闪一下图标」，直接报错别装
            if entries.isEmpty {
                try? FileManager.default.removeItem(at: out)
                yxqPackFailReason = "打出来的包一个条目都没有"
                throw LocalSignError.zip
            }
            iconBox.path = Self.exportIcon(app: app, destDir: signedDir, key: stamp)
            if usingWorkspace != nil { WorkspaceCache.clear(ipa); WorkspaceCache.refreshInBackground(ipa) }
            return LocalSignResult(ipa: out,
                                   bundleId: info.bundleId.isEmpty ? certBundle : info.bundleId,
                                   version: info.version,
                                   name: info.name.isEmpty ? baseName : info.name)
        }.value

        if !provAppIdText.isEmpty {
            let wildcard = provAppIdText.contains("*")
            let matched = wildcard || provAppIdText.hasSuffix(result.bundleId)
            InstallLog.shared.add("描述文件 AppID=\(provAppIdText) · 包 id=\(result.bundleId) \(matched ? "匹配" : "不同（保留原包名，签名标识按描述文件写）")")
        }

        // 给产物写一份同名 .json 元信息，列表里直接读，不用解包
        var meta: [String: Any] = [
            "name": result.name,
            "bundleId": result.bundleId,
            "version": result.version,
            "time": Int(Date().timeIntervalSince1970),
            "modifyOnly": options.modifyOnly
        ]
        if let icon = iconBox.path { meta["iconPath"] = icon }
        if let d = try? JSONSerialization.data(withJSONObject: meta, options: []) {
            try? d.write(to: out.deletingPathExtension().appendingPathExtension("json"))
        }

        return result
    }

    /// 读取签名产物信息；老产物没图标时现场解包抽一次并写回 json
    static func signedItem(_ ipa: URL) -> SignedItem {
        let base = ipa.deletingPathExtension().lastPathComponent
        let jsonURL = ipa.deletingPathExtension().appendingPathExtension("json")
        var name = base
        var bundleId = ""
        var version = "1.0"
        var iconPath: String?
        var modifyOnly = false

        if let d = try? Data(contentsOf: jsonURL),
           let m = try? JSONSerialization.jsonObject(with: d, options: []) as? [String: Any] {
            name = m["name"] as? String ?? base
            bundleId = m["bundleId"] as? String ?? ""
            version = m["version"] as? String ?? "1.0"
            iconPath = m["iconPath"] as? String
            modifyOnly = m["modifyOnly"] as? Bool ?? false
        }

        if let p = iconPath, FileManager.default.fileExists(atPath: p) {
            // 有就用
        } else {
            let info = inspectIPA(ipa)
            if bundleId.isEmpty { bundleId = info.bundleId }
            if info.version != "1.0" { version = info.version }
            if info.name != base { name = info.name }
            if let src = info.iconPath {
                let dir = ipa.deletingLastPathComponent().appendingPathComponent("icons", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent(base + ".png")
                try? FileManager.default.removeItem(at: dst)
                if (try? FileManager.default.copyItem(atPath: src, toPath: dst.path)) != nil {
                    iconPath = dst.path
                }
            }
            var m: [String: Any] = ["name": name, "bundleId": bundleId, "version": version, "modifyOnly": modifyOnly]
            if let iconPath { m["iconPath"] = iconPath }
            if let d = try? JSONSerialization.data(withJSONObject: m, options: []) {
                try? d.write(to: jsonURL)
            }
        }

        return SignedItem(url: ipa, name: name, bundleId: bundleId, version: version, iconPath: iconPath, modifyOnly: modifyOnly)
    }

    /// 读取签名产物的元信息（名称 / bundleId / 版本）
    static func readMeta(_ ipa: URL) -> (name: String, bundleId: String, version: String) {
        let url = ipa.deletingPathExtension().appendingPathExtension("json")
        guard let d = try? Data(contentsOf: url),
              let m = try? JSONSerialization.jsonObject(with: d, options: []) as? [String: Any] else {
            return (ipa.deletingPathExtension().lastPathComponent, "", "1.0")
        }
        return (m["name"] as? String ?? ipa.deletingPathExtension().lastPathComponent,
                m["bundleId"] as? String ?? "",
                m["version"] as? String ?? "1.0")
    }

    /// 老产物没有 .json 时，现场解包读一次 Info.plist 拿 bundleId（安装用）
    static func bundleInfo(_ ipa: URL) -> (name: String, bundleId: String, version: String) {
        let i = inspectIPA(ipa)
        return (i.name, i.bundleId, i.version)
    }

    /// 文件头是不是 ZIP（IPA 就是 zip）。用来识破「下载地址返回网页/JSON」的假包。
    static func isIPAZip(_ url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        let head = try? fh.read(upToCount: 4)
        let bytes = (head ?? nil) ?? Data()
        try? fh.close()
        guard bytes.count >= 4 else { return false }
        // PK\x03\x04 正常包，PK\x05\x06 / PK\x07\x08 空包或分卷
        return bytes[bytes.startIndex] == 0x50 && bytes[bytes.startIndex + 1] == 0x4B
    }

    /// 读 IPA 的真实名称 / bundleId / 版本 / 可执行文件 / 最低系统，并把图标抽到本地
    static func inspectIPA(_ ipa: URL) -> (name: String, bundleId: String, version: String, exe: String, minOS: String, iconPath: String?) {
        let fm = FileManager.default
        let fallbackName = ipa.deletingPathExtension().lastPathComponent
        let work = fm.temporaryDirectory.appendingPathComponent("inspect-\(UUID().uuidString)")
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        guard yxq_unzip_meta(ipa.path, work.path) == 0 else {
            return (fallbackName, "", "1.0", "", "", nil)
        }
        let payload = work.appendingPathComponent("Payload")
        let apps = (try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil, options: [])) ?? []
        guard let app = apps.first(where: { $0.pathExtension.lowercased() == "app" }) else {
            return (fallbackName, "", "1.0", "", "", nil)
        }

        let infoURL = app.appendingPathComponent("Info.plist")
        guard let d = try? Data(contentsOf: infoURL),
              let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
              let pl = any as? [String: Any] else {
            return (fallbackName, "", "1.0", "", "", nil)
        }

        let name = (pl["CFBundleDisplayName"] as? String)
            ?? (pl["CFBundleName"] as? String)
            ?? fallbackName
        let bid = pl["CFBundleIdentifier"] as? String ?? ""
        let ver = (pl["CFBundleShortVersionString"] as? String)
            ?? (pl["CFBundleVersion"] as? String) ?? "1.0"
        let exe = pl["CFBundleExecutable"] as? String ?? ""
        let minOS = pl["MinimumOSVersion"] as? String ?? ""

        // 图标：CFBundleIcons → CFBundlePrimaryIcon → CFBundleIconFiles 的最后一个
        var iconName: String?
        if let icons = pl["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let last = files.last {
            iconName = last
        }
        if iconName == nil, let files = pl["CFBundleIconFiles"] as? [String] {
            iconName = files.last
        }
        if iconName == nil,
           let icons = pl["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let names = primary["CFBundleIconName"] as? String {
            iconName = names
        }

        var iconPath: String?
        if let iconName {
            let contents = (try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
            let pngs = contents.filter { $0.pathExtension.lowercased() == "png" }
            let match = pngs.first { url in
                let base = url.deletingPathExtension().lastPathComponent
                let clean = base.replacingOccurrences(of: "@2x", with: "").replacingOccurrences(of: "@3x", with: "")
                return clean == iconName || base == iconName
            } ?? pngs.filter { url in
                let base = url.deletingPathExtension().lastPathComponent.lowercased()
                return base.hasPrefix(iconName.lowercased())
            }.max(by: { (a, b) in
                let sa = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let sb = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return sa < sb
            })
            if let match {
                let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Pending/icons", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent("\(UUID().uuidString).png")
                if (try? fm.copyItem(at: match, to: dst)) != nil {
                    iconPath = dst.path
                }
            }
        }

        // Info.plist 里没写图标名（或图标名对不上文件）时的兜底：
        // 先认名字（AppIcon* / Icon*），再挑最大方图。直接挑最大方图会挑到微信表情包这类无关大图。
        if iconPath == nil {
            let contents = (try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
            let pngs = contents.filter {
                let low = $0.lastPathComponent.lowercased()
                return ($0.pathExtension.lowercased() == "png" || low.hasPrefix("itunesartwork"))
                    && !low.contains("launch")
            }
            func squarePx(_ u: URL) -> Int? {
                guard let img = UIImage(contentsOfFile: u.path) else { return nil }
                let w = Int(img.size.width), h = Int(img.size.height)
                guard w >= 60, h >= 60, abs(w - h) <= max(4, min(w, h) / 5) else { return nil }
                return w * h
            }
            let named = pngs.filter {
                let b = $0.deletingPathExtension().lastPathComponent.lowercased()
                return b.hasPrefix("appicon") || b == "icon" || b.hasPrefix("itunesartwork")
            }
            var best: (URL, Int)?
            for p in (named.isEmpty ? pngs : named) {
                guard let px = squarePx(p) else { continue }
                if best == nil || px > best!.1 { best = (p, px) }
            }
            // 名字优先那批都不合格时，再退回全部 png
            if best == nil, !named.isEmpty {
                for p in pngs {
                    guard let px = squarePx(p) else { continue }
                    if best == nil || px > best!.1 { best = (p, px) }
                }
            }
            if let best {
                let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Pending/icons", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent("\(UUID().uuidString).png")
                if (try? fm.copyItem(at: best.0, to: dst)) != nil {
                    iconPath = dst.path
                }
            }
        }

        // 最后一层：IPA 顶层的 icon.png / iTunesArtwork（别人签好的包常见）
        if iconPath == nil {
            let tops = (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            let cand = tops.filter {
                let low = $0.lastPathComponent.lowercased()
                return low == "icon.png" || low.hasPrefix("itunesartwork")
            }.sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
            for c in cand {
                guard UIImage(contentsOfFile: c.path) != nil else { continue }
                let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Pending/icons", isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let dst = dir.appendingPathComponent("\(UUID().uuidString).png")
                if (try? fm.copyItem(at: c, to: dst)) != nil {
                    iconPath = dst.path
                    break
                }
            }
        }

        return (name, bid, ver, exe, minOS, iconPath)
    }

    /// 列出 IPA 内已有的插件（appex / framework / dylib），用于签名页「原生」列表
    static func scanBundlePlugins(_ ipa: URL) -> [BundlePlugin] {
        scanBundleDetail(ipa).plugins
    }

    struct BundleScan {
        var plugins: [BundlePlugin] = []
        var injected: [BundlePlugin] = []
        var rpaths: [String] = []
        var unzipCode: Int32 = 0
        var appFound: Bool = false
    }

    static func scanBundleDetail(_ ipa: URL, exeName: String = "") -> BundleScan {
        // 先用 ZIP 目录做“秒扫”：不解压、不占内存，先把包内插件列出来。
        // 微信这种 500MB 主程序的包，真正解压扫描很容易卡死；以目录结果为准。
        let indexed = zipPlugins(ipa)
        let large = indexed.count > 0 && isLargeIPA(ipa)
        if large {
            return BundleScan(plugins: indexed.filter { $0.kind != "dylib" },
                              injected: indexed.filter { $0.kind == "dylib" },
                              rpaths: [], unzipCode: 0, appFound: true)
        }

        // 小包继续解压读依赖；大包走上面的目录秒扫，避免 500MB 主程序把内存打满。
        let staged = stageBundlePlugins(ipa, exeName: exeName)
        defer { try? FileManager.default.removeItem(at: staged.dir) }
        var merged = staged.items
        let existing = Set(merged.map { $0.relPath })
        merged.append(contentsOf: indexed.filter { !existing.contains($0.relPath) })
        return BundleScan(plugins: merged.filter { $0.kind != "dylib" },
                          injected: merged.filter { $0.kind == "dylib" },
                          rpaths: staged.rpaths,
                          unzipCode: staged.code,
                          appFound: staged.appFound || !indexed.isEmpty)
    }

    /// 这个 IPA 到底有没有签名：看包内有没有 _CodeSignature/CodeResources（解 ZIP 目录，不解压）
    static func isSigned(_ ipa: URL) -> Bool {
        let raw = yxq_zip_list(ipa.path)
        if raw.isEmpty { return false }
        return raw.contains("_CodeSignature/CodeResources")
    }

    private static func isLargeIPA(_ ipa: URL) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: ipa.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        return size > 50 * 1024 * 1024
    }

    /// 不解压的兜底扫描：直接读 ZIP 目录，先把插件名字列出来。
    /// 依赖胶囊需要解压后才能读；但至少不会因为主程序太大而整页空白。
    static func zipPlugins(_ ipa: URL) -> [BundlePlugin] {
        let raw = yxq_zip_list(ipa.path)
        guard !raw.isEmpty else { return [] }
        var out: [BundlePlugin] = []
        var seen = Set<String>()
        for line in raw.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            guard let first = fields.first else { continue }
            let name = String(first)
            let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, parts[0] == "Payload", parts[1].lowercased().hasSuffix(".app") else { continue }
            let rest = Array(parts.dropFirst(2))
            var pluginName = ""
            var kind = ""
            var rel = ""
            if rest.count == 2, rest[0] == "Frameworks", rest[1].lowercased().hasSuffix(".dylib") {
                pluginName = rest[1]
                kind = "dylib"
                rel = "Frameworks/\(rest[1])"
            } else if rest.count >= 3, rest[0] == "Frameworks", rest[1].lowercased().hasSuffix(".framework") {
                pluginName = String(rest[1].dropLast(10))
                kind = "Framework"
                rel = "Frameworks/\(rest[1])"
            } else if rest.count >= 2, rest[0] == "PlugIns", rest[1].lowercased().hasSuffix(".appex") {
                pluginName = String(rest[1].dropLast(6))
                kind = "扩展"
                rel = "PlugIns/\(rest[1])"
            } else if rest.count == 1, rest[0].lowercased().hasSuffix(".dylib") {
                pluginName = rest[0]
                kind = "dylib"
                rel = rest[0]
            } else {
                continue
            }
            guard !pluginName.isEmpty, !seen.contains(rel) else { continue }
            seen.insert(rel)
            out.append(BundlePlugin(name: pluginName, kind: kind, path: ipa.path,
                                    relPath: rel, dependencies: [], installName: ""))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// 解包到临时目录并返回插件；只解扫描需要的目录，别把 500MB 主程序全读进内存。
    static func stageBundlePlugins(_ ipa: URL, exeName: String = "") -> (dir: URL, items: [BundlePlugin], rpaths: [String], code: Int32, appFound: Bool) {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("plugins-\(UUID().uuidString)")
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        let code = yxq_unzip_scan(ipa.path, work.path, exeName)
        guard code == 0 else { return (work, [], [], code, false) }
        let payload = work.appendingPathComponent("Payload")
        let apps = (try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil)) ?? []
        guard let app = apps.first(where: { $0.pathExtension.lowercased() == "app" }) else { return (work, [], [], 0, false) }

        var list: [BundlePlugin] = []
        let appPrefix = app.path.hasSuffix("/") ? app.path : app.path + "/"
        func relPath(_ p: String) -> String {
            p.hasPrefix(appPrefix) ? String(p.dropFirst(appPrefix.count)) : URL(fileURLWithPath: p).lastPathComponent
        }
        func makePlugin(_ item: URL, name: String, kind: String) -> BundlePlugin {
            let info = MachOInspector.inspect(MachOInspector.pluginBinary(item))
            return BundlePlugin(name: name, kind: kind, path: item.path,
                                relPath: relPath(item.path),
                                dependencies: info.displayDependencies,
                                installName: info.installName)
        }

        let plugins = app.appendingPathComponent("PlugIns")
        for item in (try? fm.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil)) ?? [] {
            if item.pathExtension.lowercased() == "appex" {
                list.append(makePlugin(item, name: item.deletingPathExtension().lastPathComponent, kind: "扩展"))
            }
        }
        let frameworks = app.appendingPathComponent("Frameworks")
        for item in (try? fm.contentsOfDirectory(at: frameworks, includingPropertiesForKeys: nil)) ?? [] {
            let ext = item.pathExtension.lowercased()
            if ext == "framework" {
                list.append(makePlugin(item, name: item.deletingPathExtension().lastPathComponent, kind: "Framework"))
            } else if ext == "dylib" {
                list.append(makePlugin(item, name: item.lastPathComponent, kind: "dylib"))
            }
        }
        for item in (try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] {
            if item.pathExtension.lowercased() == "dylib" {
                list.append(makePlugin(item, name: item.lastPathComponent, kind: "dylib"))
            }
        }
        // 去重，系统 Swift/Objective-C 库不展示
        let filtered = Array(Set(list.filter {
            !$0.name.hasPrefix("libswift") && $0.name != "libobjc" && $0.name != "libSystem"
        })).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let rpaths: [String]
        if let exe = mainExecutable(app) {
            rpaths = MachOInspector.inspect(exe).rpaths
        } else {
            rpaths = []
        }
        return (work, filtered, rpaths, 0, true)
    }

    /// 从 .app 里找主图标 PNG 的原始文件
    static func iconSourceURL(app: URL) -> URL? {
        let infoURL = app.appendingPathComponent("Info.plist")
        guard let d = try? Data(contentsOf: infoURL),
              let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
              let pl = any as? [String: Any] else { return nil }

        var iconName: String?
        if let icons = pl["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let last = files.last {
            iconName = last
        }
        if iconName == nil, let files = pl["CFBundleIconFiles"] as? [String] {
            iconName = files.last
        }
        if iconName == nil,
           let icons = pl["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let name = primary["CFBundleIconName"] as? String {
            iconName = name
        }

        let contents = (try? FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let pngs = contents.filter { $0.pathExtension.lowercased() == "png" }
        if let iconName {
            if let hit = pngs.first(where: { url in
                let base = url.deletingPathExtension().lastPathComponent
                let clean = base.replacingOccurrences(of: "@2x", with: "").replacingOccurrences(of: "@3x", with: "")
                return clean == iconName || base == iconName
            }) { return hit }
        }
        // 兜底：常见的 AppIcon 命名
        if let hit = pngs.first(where: { $0.lastPathComponent.hasPrefix("AppIcon60x60") || $0.lastPathComponent.hasPrefix("AppIcon76x76") }) {
            return hit
        }
        return pngs.first
    }

    /// 把图标复制到指定目录，返回新路径
    static func exportIcon(app: URL, destDir: URL, key: Int) -> String? {
        guard let src = iconSourceURL(app: app) else { return nil }
        let dir = destDir.appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dst = dir.appendingPathComponent("\(key).png")
        try? FileManager.default.removeItem(at: dst)
        guard (try? FileManager.default.copyItem(at: src, to: dst)) != nil else { return nil }
        return dst.path
    }

    static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>| ")
        return s.components(separatedBy: bad).joined(separator: "_")
    }

    /// Bundle ID 清洗：只保留 A-Z a-z 0-9 . -，去掉 emoji / 中文 / 空格等，兜底成 com.yxqsign.app
    static func sanitizeBundleId(_ raw: String) -> String {
        var out = ""
        for u in raw.unicodeScalars {
            let v = u.value
            let ok = (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || v == 45 || v == 46
            if ok { out.unicodeScalars.append(u) }
        }
        while out.hasPrefix(".") { out.removeFirst() }
        while out.hasSuffix(".") { out.removeLast() }
        if out.isEmpty { return "com.yxqsign.app" }
        if !out.contains(".") { out += ".yxq" }
        return out
    }

    /// 只修改模式：把 Info.plist、图标、目录清理一次性做完，不签名
    static func applyEdits(_ app: URL, options: SignOptions, bundleId: String) throws {
        let fm = FileManager.default
        let url = app.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: url),
              var pl = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw LocalSignError.signFailed("读不到 Info.plist")
        }

        let name = options.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawMainId = (pl["CFBundleIdentifier"] as? String) ?? ""
        if !name.isEmpty {
            pl["CFBundleDisplayName"] = name
            pl["CFBundleName"] = name
        }
        if !bundleId.isEmpty {
            pl["CFBundleIdentifier"] = bundleId
        }
        let ver = options.version.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ver.isEmpty {
            pl["CFBundleShortVersionString"] = ver
            pl["CFBundleVersion"] = ver
        }
        let minOS = options.minOS.trimmingCharacters(in: .whitespacesAndNewlines)
        if !minOS.isEmpty {
            pl["MinimumOSVersion"] = minOS
        }
        if options.enableDocs {
            pl["UIFileSharingEnabled"] = true
            pl["LSSupportsOpeningDocumentsInPlace"] = true
        }
        if options.removeURLTypes {
            pl.removeValue(forKey: "CFBundleURLTypes")
        }
        if options.ipadFullScreen {
            pl["UIRequiresFullScreen"] = true
        }
        if options.removeUISupported {
            pl.removeValue(forKey: "UISupportedDevices")
        }
        if options.fixWhiteIcon {
            Self.fixWhiteIcon(app, pl: &pl)
        }
        // Bundle ID 只允许 字母 / 数字 / 点 / 横线；抖音改版包常用 emoji 后缀（com.ss.iphone.ugc.Aweme😡），
        // 这种 id 系统装完会直接把图标收走，必须先洗成合法字符
        if let rawId = pl["CFBundleIdentifier"] as? String {
            let clean = Self.sanitizeBundleId(rawId)
            if clean != rawId {
                pl["CFBundleIdentifier"] = clean
                InstallLog.shared.add("Bundle ID 含非法字符，已改为 \(clean)")
            }
        }
        let out = try PropertyListSerialization.data(fromPropertyList: pl, format: .xml, options: 0)
        try out.write(to: url)

        if !options.iconPath.isEmpty {
            Self.replaceIcon(app, png: options.iconPath, plist: pl)
        }
        if options.removeProvision {
            try? fm.removeItem(at: app.appendingPathComponent("embedded.mobileprovision"))
        }
        if options.removePlugins {
            try? fm.removeItem(at: app.appendingPathComponent("PlugIns"))
        }
        if options.removeWatch {
            try? fm.removeItem(at: app.appendingPathComponent("Watch"))
        }
        if options.removeFrameworks {
            try? fm.removeItem(at: app.appendingPathComponent("Frameworks"))
        }
        if options.cleanJailbreak {
            Self.cleanJailbreakArtifacts(app)
        }
        // 原生列表里逐项标记移除的插件
        for rel in options.removedNativePlugins {
            let safe = rel.replacingOccurrences(of: "..", with: "")
            guard !safe.isEmpty else { continue }
            try? fm.removeItem(at: app.appendingPathComponent(safe))
        }
        // 扩展包名必须挂在主包名下面，否则系统下载完 IPA 也会拒装
        Self.alignExtensionIds(app, origMainId: rawMainId)
    }

    /// iOS 硬规则：每个 .appex / 内嵌 .app 的 CFBundleIdentifier 必须以「主包 CFBundleIdentifier + .」开头。
    /// 抖音这类改版包主包名被加了后缀（com.ss.iphone.ugc.Aweme → …Aweme.1），
    /// 但 PlugIns 里的扩展还是老前缀，系统校验宿主关系不通过，表现就是 IPA 下完却装不上。
    /// 这里先把每个扩展的原 id 打进日志，再按主包名对齐。
    static func alignExtensionIds(_ app: URL, origMainId: String) {
        let fm = FileManager.default
        guard let md = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
              let mp = try? PropertyListSerialization.propertyList(from: md, options: [], format: nil) as? [String: Any],
              let mainId = mp["CFBundleIdentifier"] as? String, !mainId.isEmpty else { return }
        var subs: [URL] = []
        if let en = fm.enumerator(at: app, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for case let u as URL in en {
                let ext = u.pathExtension.lowercased()
                guard ext == "appex" || (ext == "app" && u.path != app.path) else { continue }
                subs.append(u)
            }
        }
        guard !subs.isEmpty else {
            InstallLog.shared.add("扩展检查：包内没有扩展，主包 id=\(mainId)")
            return
        }
        var fixed = 0
        for u in subs.sorted(by: { $0.path < $1.path }) {
            let pu = u.appendingPathComponent("Info.plist")
            guard let d = try? Data(contentsOf: pu),
                  var pl = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any],
                  let old = pl["CFBundleIdentifier"] as? String, !old.isEmpty else {
                InstallLog.shared.add("扩展检查：\(u.lastPathComponent) 读不到包 id")
                continue
            }
            if old == mainId || old.hasPrefix(mainId + ".") {
                InstallLog.shared.add("扩展检查：\(u.lastPathComponent) id=\(old) 已挂在主包下")
                continue
            }
            var newId: String
            if !origMainId.isEmpty, old.hasPrefix(origMainId + ".") {
                newId = mainId + old.dropFirst(origMainId.count)
            } else {
                // 前缀完全对不上（原包就已被改过名），拿扩展自己最后一段挂到主包名下
                let tail = old.split(separator: ".").last.map(String.init) ?? u.deletingPathExtension().lastPathComponent
                newId = mainId + "." + tail
            }
            newId = Self.sanitizeBundleId(newId)
            InstallLog.shared.add("扩展检查：\(u.lastPathComponent) id=\(old) 不在主包 \(mainId) 下 → 改为 \(newId)")
            pl["CFBundleIdentifier"] = newId
            // Watch  companion 指回宿主，一并对齐
            if let wk = pl["WKCompanionAppBundleIdentifier"] as? String, !wk.isEmpty, wk != mainId {
                pl["WKCompanionAppBundleIdentifier"] = mainId
            }
            if var ns = pl["NSExtension"] as? [String: Any],
               let attrs = ns["NSExtensionAttributes"] as? [String: Any],
               let wkApp = attrs["WKAppBundleIdentifier"] as? String, wkApp != mainId {
                var a = attrs; a["WKAppBundleIdentifier"] = mainId
                ns["NSExtensionAttributes"] = a
                pl["NSExtension"] = ns
            }
            if let out = try? PropertyListSerialization.data(fromPropertyList: pl, format: .xml, options: 0) {
                if (try? out.write(to: pu)) != nil { fixed += 1 }
            }
        }
        InstallLog.shared.add("扩展检查：共 \(subs.count) 个扩展，主包 id=\(mainId)，已对齐 \(fixed) 个")
    }

    /// 白图标修复：用包里最大的 png 补齐 AppIcon 的标准文件名，并修正 Info.plist 声明
    static func fixWhiteIcon(_ app: URL, pl: inout [String: Any]) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
        let pngs = files.filter { $0.pathExtension.lowercased() == "png" }
        let largest = pngs.max { a, b in
            let sa = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let sb = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sa < sb
        }
        let targets = ["AppIcon60x60@2x.png", "AppIcon60x60@3x.png", "AppIcon76x76@2x~ipad.png"]
        if let largest {
            for name in targets {
                let dst = app.appendingPathComponent(name)
                if !fm.fileExists(atPath: dst.path) {
                    try? fm.copyItem(at: largest, to: dst)
                }
            }
        }
        pl["CFBundleIconFiles"] = ["AppIcon60x60"]
        var primary: [String: Any] = ["CFBundleIconFiles": ["AppIcon60x60"]]
        if let old = pl["CFBundleIcons"] as? [String: Any],
           let oldPrimary = old["CFBundlePrimaryIcon"] as? [String: Any] {
            primary.merge(oldPrimary) { _, new in new }
        }
        pl["CFBundleIcons"] = ["CFBundlePrimaryIcon": primary]
        pl["CFBundleIcons~ipad"] = ["CFBundlePrimaryIcon": ["CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"]]]
    }

    /// 清理已知越狱相关文件；不重写 Mach-O 的 Load Command，避免破坏签名
    static func cleanJailbreakArtifacts(_ app: URL) {
        let fm = FileManager.default
        let names: Set<String> = [
            "cydiasubstrate.dylib", "cydiasubstrate.framework", "libsubstrate.dylib",
            "substrateloader.dylib", "mobilesubstrate.dylib", "ellekit.dylib",
            "ellekit.framework", "libhooker.dylib", "libhooker.framework",
            "tweakinject.dylib", "libjailbreak.dylib", "libroot.dylib", "libhookerx.dylib"
        ]
        let dirs = [app, app.appendingPathComponent("Frameworks"), app.appendingPathComponent("PlugIns")]
        for dir in dirs {
            let list = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [])) ?? []
            for u in list {
                let key = u.lastPathComponent.lowercased()
                if names.contains(key) || names.contains(key.replacingOccurrences(of: ".framework", with: "")) {
                    try? fm.removeItem(at: u)
                }
            }
        }
    }

    /// 用一张 png 覆盖包里现有的所有 AppIcon 尺寸文件
    static func replaceIcon(_ app: URL, png path: String, plist: [String: Any]) {
        guard let img = UIImage(contentsOfFile: path) else { return }
        let fm = FileManager.default
        var bases: Set<String> = ["AppIcon60x60", "AppIcon76x76"]
        if let icons = plist["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            bases.formUnion(files)
        }
        let list = (try? fm.contentsOfDirectory(at: app, includingPropertiesForKeys: nil, options: [])) ?? []
        var wrote = false
        for u in list where u.pathExtension.lowercased() == "png" {
            let stem = u.deletingPathExtension().lastPathComponent
            if bases.contains(where: { stem.hasPrefix($0) }), let d = img.pngData() {
                try? d.write(to: u)
                wrote = true
            }
        }
        if !wrote, let d = img.pngData() {
            try? d.write(to: app.appendingPathComponent("AppIcon60x60@2x.png"))
        }
    }

    /// 把 dylib / framework 放进 App 目录，并注入到主二进制
    static func placePlugins(_ app: URL, options: SignOptions) throws {
        let fm = FileManager.default
        guard let exe = Self.mainExecutable(app) else { throw LocalSignError.unzip }
        let destFolder: URL
        if options.injectDir == .frameworks {
            destFolder = app.appendingPathComponent("Frameworks", isDirectory: true)
            try? fm.createDirectory(at: destFolder, withIntermediateDirectories: true)
        } else {
            destFolder = app
        }

        // 先按文件真实内容落地：zip / deb / gzip 自动解开取里面的 dylib，
        // 不再把压缩包当 dylib 硬注入（这是「不是有效的 Mach-O」的主因）。
        var files: [String] = []
        for path in options.injectFiles {
            do {
                let real = try PluginMaterialize.resolve(URL(fileURLWithPath: path))
                for r in real where !files.contains(r.path) { files.append(r.path) }
            } catch {
                throw LocalSignError.signFailed(error.localizedDescription)
            }
        }
        if files.isEmpty && !options.injectFiles.isEmpty {
            throw LocalSignError.signFailed("选的插件里没有可注入的 dylib / framework")
        }

        // 注入前预检：架构不符 / 重复注入 / 不是 Mach-O 的直接拦下
        let issues = InjectPrecheck.run(exe: exe, plugins: files, destIsFrameworks: options.injectDir == .frameworks)
        let fatal = issues.filter { $0.fatal }
        if !fatal.isEmpty {
            throw LocalSignError.signFailed("注入预检未通过：" + fatal.map { $0.text }.joined(separator: "；"))
        }

        for path in files {
            let src = URL(fileURLWithPath: path)
            let name = src.lastPathComponent
            if name.lowercased().hasSuffix(".framework") {
                let dst = app.appendingPathComponent("Frameworks", isDirectory: true).appendingPathComponent(name)
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: src, to: dst)
                let binName = (name as NSString).deletingPathExtension
                let install = options.frameworkInstallName(name, binary: binName)
                if yxq_inject(exe.path, install, options.weakInject ? 1 : 0) != 0 {
                    throw LocalSignError.signFailed("注入 \(name) 失败（可能不是有效的 Mach-O）")
                }
            } else {
                let dst = destFolder.appendingPathComponent(name)
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: src, to: dst)
                let install = options.installName(name)
                if yxq_inject(exe.path, install, options.weakInject ? 1 : 0) != 0 {
                    throw LocalSignError.signFailed("注入 \(name) 失败（可能不是有效的 dylib）")
                }
            }
        }
    }

    static func mainExecutable(_ app: URL) -> URL? {
        guard let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
              let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
              let pl = any as? [String: Any],
              var exe = pl["CFBundleExecutable"] as? String else { return nil }
        exe = exe.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = app.appendingPathComponent(exe)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func tail(_ text: String) -> String {
        let lines = text.split(separator: "\n").map { String($0) }.filter { !$0.isEmpty }
        let last = lines.suffix(4).joined(separator: " · ")
        return last.isEmpty ? "未知错误（返回码非 0）" : String(last.prefix(400))
    }

    /// 读 Mach-O 里的 cryptid（LC_ENCRYPTION_INFO / LC_ENCRYPTION_INFO_64）。
    /// 1 = 主程序还是 App Store FairPlay 加密（没砸壳）；0 = 未加密；-1 = 读不出来。
    static func fairPlayCryptId(_ url: URL) -> Int {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return -1 }
        defer { try? fh.close() }
        func bytes(_ off: UInt64, _ n: Int) -> [UInt8] {
            try? fh.seek(toOffset: off)
            let d = (try? fh.read(upToCount: n)) ?? Data()
            return [UInt8](d)
        }
        func le32(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
        }
        func be32(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) | (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
        }
        let head = bytes(0, 4096)
        guard head.count >= 32 else { return -1 }
        var sliceOff: UInt64 = 0
        let magicBE = be32(head, 0)
        if magicBE == 0xCAFE_BABE || magicBE == 0xCAFE_BABF {
            // fat 包：挑 arm64 那一片，挑不到就用第一片
            let n = Int(be32(head, 4))
            let is64 = magicBE == 0xCAFE_BABF
            let stride = is64 ? 32 : 20
            var best: UInt64 = 0
            for i in 0..<max(0, min(n, 32)) {
                let p = 8 + i * stride
                guard p + stride <= head.count else { break }
                let cpu = be32(head, p)
                let off = is64
                    ? (UInt64(be32(head, p + 8)) << 32) | UInt64(be32(head, p + 12))
                    : UInt64(be32(head, p + 8))
                if best == 0 { best = off }
                if cpu == 0x0100_000C { best = off; break }
            }
            guard best > 0 else { return -1 }
            sliceOff = best
        }
        let mh = bytes(sliceOff, 1 << 20)
        guard mh.count >= 32 else { return -1 }
        let m = le32(mh, 0)
        var headerSize = 0
        if m == 0xFEED_FACF { headerSize = 32 }
        else if m == 0xFEED_FACE { headerSize = 28 }
        else { return -1 }
        let ncmds = Int(le32(mh, 16))
        var p = headerSize
        for _ in 0..<max(0, min(ncmds, 4096)) {
            guard p + 8 <= mh.count else { break }
            let cmd = le32(mh, p)
            let sz = Int(le32(mh, p + 4))
            if sz <= 0 { break }
            if cmd == 0x21 || cmd == 0x2C {
                guard p + 20 <= mh.count else { return -1 }
                return Int(le32(mh, p + 16))
            }
            p += sz
        }
        return 0
    }

    /// 读主程序代码签名里「真正写进去」的 entitlements。
    /// SuperBlob(0xfade0cc0) → CSSLOT_ENTITLEMENTS(5) → Blob(0xfade7171) → XML plist。
    /// 系统安装时校验的就是这份，不是描述文件里那份，所以必须单独核对。
    static func signedEntitlements(_ url: URL) -> [String: Any]? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        func bytes(_ off: UInt64, _ n: Int) -> [UInt8] {
            try? fh.seek(toOffset: off)
            return [UInt8]((try? fh.read(upToCount: n)) ?? Data())
        }
        func le32(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return UInt32(b[i]) | (UInt32(b[i+1]) << 8) | (UInt32(b[i+2]) << 16) | (UInt32(b[i+3]) << 24)
        }
        func be32(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return (UInt32(b[i]) << 24) | (UInt32(b[i+1]) << 16) | (UInt32(b[i+2]) << 8) | UInt32(b[i+3])
        }
        let head = bytes(0, 4096)
        guard head.count >= 32 else { return nil }
        var sliceOff: UInt64 = 0
        let magicBE = be32(head, 0)
        if magicBE == 0xCAFE_BABE || magicBE == 0xCAFE_BABF {
            let n = Int(be32(head, 4))
            let is64 = magicBE == 0xCAFE_BABF
            let stride = is64 ? 32 : 20
            var best: UInt64 = 0
            for i in 0..<max(0, min(n, 32)) {
                let p = 8 + i * stride
                guard p + stride <= head.count else { break }
                let cpu = be32(head, p)
                let off = is64
                    ? (UInt64(be32(head, p + 8)) << 32) | UInt64(be32(head, p + 12))
                    : UInt64(be32(head, p + 8))
                if best == 0 { best = off }
                if cpu == 0x0100_000C { best = off; break }
            }
            guard best > 0 else { return nil }
            sliceOff = best
        }
        let mh = bytes(sliceOff, 1 << 20)
        guard mh.count >= 32 else { return nil }
        let m = le32(mh, 0)
        var headerSize = 0
        if m == 0xFEED_FACF { headerSize = 32 }
        else if m == 0xFEED_FACE { headerSize = 28 }
        else { return nil }
        let ncmds = Int(le32(mh, 16))
        var p = headerSize
        var sigOff: UInt64 = 0
        var sigLen: Int = 0
        for _ in 0..<max(0, min(ncmds, 4096)) {
            guard p + 8 <= mh.count else { break }
            let cmd = le32(mh, p)
            let sz = Int(le32(mh, p + 4))
            if sz <= 0 { break }
            if cmd == 0x1D { // LC_CODE_SIGNATURE
                guard p + 16 <= mh.count else { return nil }
                sigOff = sliceOff + UInt64(le32(mh, p + 8))
                sigLen = Int(le32(mh, p + 12))
                break
            }
            p += sz
        }
        guard sigOff > 0, sigLen > 12 else { return nil }
        let sb = bytes(sigOff, min(sigLen, 4 << 20))
        guard sb.count >= 12, be32(sb, 0) == 0xFADE_0CC0 else { return nil }
        let nBlob = Int(be32(sb, 8))
        for i in 0..<max(0, min(nBlob, 64)) {
            let q = 12 + i * 8
            guard q + 8 <= sb.count else { break }
            if be32(sb, q) != 5 { continue }
            let off = Int(be32(sb, q + 4))
            guard off + 8 <= sb.count, be32(sb, off) == 0xFADE_7171 else { return nil }
            let len = Int(be32(sb, off + 4))
            guard len > 8, off + len <= sb.count else { return nil }
            let xml = Data(sb[(off + 8)..<(off + len)])
            return (try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil)) as? [String: Any]
        }
        return nil
    }

    /// 签名产物结构自检：把「LC 能装的包」里我逐项核对过的那几个字段全打出来，
    /// 出问题时只看日志就能和参照包对齐，不用把几百 MB 的 IPA 导出来回传。
    /// 参照值（LC 实测能装的小红书包）：CD 两份 hashType=1/2、ident=com.xingin.discover、
    /// CodeResources files=1438 files2=1436、主程序 0755、UISupportedDevices 已删。
    static func auditSigned(_ app: URL, exe: String) {
        let fm = FileManager.default
        // 1. Info.plist 现场
        if let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
           let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
           let pl = any as? [String: Any] {
            let bid = pl["CFBundleIdentifier"] as? String ?? "无"
            let usd = (pl["UISupportedDevices"] as? [String])?.count ?? 0
            let mo = pl["MinimumOSVersion"] as? String ?? "无"
            InstallLog.shared.add("产物 Info.plist：包 id=\(bid) · 机型白名单 \(usd == 0 ? "已清空" : "仍有 \(usd) 个（异常）") · 最低系统 \(mo)")
        }
        // 2. CodeResources 计数
        let cs = app.appendingPathComponent("_CodeSignature/CodeResources")
        if let d = try? Data(contentsOf: cs),
           let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
           let pl = any as? [String: Any] {
            let f1 = (pl["files"] as? [String: Any])?.count ?? 0
            let f2 = (pl["files2"] as? [String: Any])?.count ?? 0
            let hasProv = (pl["files"] as? [String: Any])?["embedded.mobileprovision"] != nil
            InstallLog.shared.add("产物 CodeResources：files=\(f1) · files2=\(f2) · 描述文件\(hasProv ? "已纳入哈希" : "未纳入哈希（异常）")")
        } else {
            InstallLog.shared.add("产物 CodeResources：读不到（异常）")
        }
        // 3. 主程序权限位
        let exeURL = app.appendingPathComponent(exe)
        let perm = ((try? fm.attributesOfItem(atPath: exeURL.path))?[.posixPermissions] as? NSNumber)?.intValue ?? -1
        InstallLog.shared.add("产物主程序：\(exe) 权限 \(perm < 0 ? "读不到" : String(format: "%o", perm))\(perm >= 0 && (perm & 0o111) == 0 ? "（丢了可执行位，异常）" : "")")
        // 4. 代码签名 SuperBlob 结构
        guard let fh = try? FileHandle(forReadingFrom: exeURL) else { return }
        defer { try? fh.close() }
        func rd(_ off: UInt64, _ n: Int) -> [UInt8] {
            try? fh.seek(toOffset: off)
            return [UInt8]((try? fh.read(upToCount: n)) ?? Data())
        }
        func le(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return UInt32(b[i]) | (UInt32(b[i+1]) << 8) | (UInt32(b[i+2]) << 16) | (UInt32(b[i+3]) << 24)
        }
        func be(_ b: [UInt8], _ i: Int) -> UInt32 {
            guard i >= 0, i + 4 <= b.count else { return 0 }
            return (UInt32(b[i]) << 24) | (UInt32(b[i+1]) << 16) | (UInt32(b[i+2]) << 8) | UInt32(b[i+3])
        }
        let head = rd(0, 4096)
        guard head.count >= 32 else { return }
        var slice: UInt64 = 0
        let mb = be(head, 0)
        if mb == 0xCAFE_BABE || mb == 0xCAFE_BABF {
            let n = Int(be(head, 4)); let is64 = mb == 0xCAFE_BABF; let st = is64 ? 32 : 20
            var best: UInt64 = 0
            for i in 0..<max(0, min(n, 32)) {
                let p = 8 + i * st
                guard p + st <= head.count else { break }
                let off = is64 ? (UInt64(be(head, p + 8)) << 32) | UInt64(be(head, p + 12)) : UInt64(be(head, p + 8))
                if best == 0 { best = off }
                if be(head, p) == 0x0100_000C { best = off; break }
            }
            guard best > 0 else { return }
            slice = best
        }
        let mh = rd(slice, 1 << 20)
        guard mh.count >= 32 else { return }
        let m = le(mh, 0)
        let hs = m == 0xFEED_FACF ? 32 : (m == 0xFEED_FACE ? 28 : 0)
        guard hs > 0 else { return }
        var p = hs
        var sigOff: UInt64 = 0
        var sigLen = 0
        for _ in 0..<max(0, min(Int(le(mh, 16)), 4096)) {
            guard p + 8 <= mh.count else { break }
            let cmd = le(mh, p); let sz = Int(le(mh, p + 4))
            if sz <= 0 { break }
            if cmd == 0x1D, p + 16 <= mh.count {
                sigOff = slice + UInt64(le(mh, p + 8)); sigLen = Int(le(mh, p + 12)); break
            }
            p += sz
        }
        guard sigOff > 0, sigLen > 12 else {
            InstallLog.shared.add("产物签名段：没有 LC_CODE_SIGNATURE（异常）")
            return
        }
        let sb = rd(sigOff, min(sigLen, 8 << 20))
        guard sb.count >= 12, be(sb, 0) == 0xFADE_0CC0 else { return }
        let n = Int(be(sb, 8))
        var cds: [String] = []
        var slots: [String] = []
        var ident = "无"
        for i in 0..<max(0, min(n, 64)) {
            let q = 12 + i * 8
            guard q + 8 <= sb.count else { break }
            let typ = be(sb, q); let off = Int(be(sb, q + 4))
            slots.append(String(format: "0x%x", typ))
            guard off + 40 <= sb.count else { continue }
            if be(sb, off) == 0xFADE_0C02 {
                let ht = sb[off + 37]
                cds.append("hashType=\(ht)")
                let io = Int(be(sb, off + 20))
                if io > 0, io < sb.count - off {
                    let sub = Array(sb[(off + io)...])
                    if let z = sub.firstIndex(of: 0) { ident = String(decoding: sub[0..<z], as: UTF8.self) }
                }
            }
        }
        InstallLog.shared.add("产物签名段：SuperBlob \(n) 槽 [\(slots.joined(separator: ","))] · CodeDirectory \(cds.count) 份 \(cds.joined(separator: " ")) · ident=\(ident)")
    }

    /// 安装预检（照 LC 的做法）：
    /// 1. 主程序仍是 App Store FairPlay 加密 → 直接拦下。重签后 installd 走 sinf 校验必失败（错误码 61），换证书也没用。
    /// 2. 删掉 SC_Info 里的 .sinf（FairPlay 签名信息），目录和 supf/supp/supx 保留 —— 与 LC 实测能装的包完全一致。
    static func preflight(_ app: URL) throws {
        let fm = FileManager.default
        var exeName = app.lastPathComponent
        if let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
           let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
           let pl = any as? [String: Any],
           let e = pl["CFBundleExecutable"] as? String, !e.isEmpty {
            exeName = e
        }
        let crypt = Self.fairPlayCryptId(app.appendingPathComponent(exeName))
        if crypt > 0 {
            // 只报不拦：有些砸壳工具把代码解密了但没把 cryptid 改回 0，硬拦会误伤能装的包
            InstallLog.shared.add("预检：主程序 \(exeName) cryptid=\(crypt) —— 头部仍标记为 FairPlay 加密。若这个包确实已砸壳，是砸壳工具没清标记；若没砸壳，重签后系统会按 sinf 校验拒装（错误码 61）")
        } else {
            InstallLog.shared.add("预检：主程序 \(exeName) \(crypt == 0 ? "cryptid=0，未加密，可重签" : "读不到 Mach-O，跳过加密检查")")
        }

        let root = app.deletingLastPathComponent().deletingLastPathComponent()
        // 机型白名单现场：原包带哪些机型，决定了换机装会不会被系统直接拒。
        if let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
           let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
           let pl = any as? [String: Any] {
            if let arr = pl["UISupportedDevices"] as? [String], !arr.isEmpty {
                let head = arr.prefix(8).joined(separator: "、")
                InstallLog.shared.add("预检：原包机型白名单 \(arr.count) 个：\(head)\(arr.count > 8 ? " …" : "")（签名时会清掉）")
            } else {
                InstallLog.shared.add("预检：原包没有机型白名单 UISupportedDevices")
            }
            if let mo = pl["MinimumOSVersion"] as? String, !mo.isEmpty {
                InstallLog.shared.add("预检：原包最低系统 \(mo)")
            }
        }
        var hits: [URL] = []
        if let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
            while let u = en.nextObject() as? URL {
                let n = u.lastPathComponent
                if n == "SC_Info" || n == "META-INF" { hits.append(u) }
            }
        }
        var done: [String] = []
        // 实测对照（逐条查过 LC 那个能装的小红书包）：SC_Info 目录和 .supf/.supp/.supx 全保留，
        // 但 .sinf 一个不剩 —— 84 条 SC_Info 里 70 个文件全是 supf/supp/supx，sinf 总数 0。
        // .sinf 是 FairPlay 的签名信息，installd 见到它就走 DRM 校验；包已砸壳、sinf 却是原包的，
        // 校验必失败，表现就是 IPA 整个下完却装不上。所以只删 .sinf，其余原样保留。
        var sinf: [URL] = []
        var keep = 0
        if let en2 = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) {
            while let u = en2.nextObject() as? URL {
                if u.pathExtension.lowercased() == "sinf" { sinf.append(u) }
                else if u.path.contains("/SC_Info/") { keep += 1 }
            }
        }
        for u in sinf {
            if (try? fm.removeItem(at: u)) != nil { done.append(u.lastPathComponent) }
        }
        if hits.isEmpty {
            InstallLog.shared.add("预检：包内没有 SC_Info / META-INF")
        } else {
            InstallLog.shared.add("预检：保留 SC_Info / META-INF 共 \(hits.count) 项")
        }
        if sinf.isEmpty {
            InstallLog.shared.add("预检：包内没有 .sinf（与 LC 能装的包一致）")
        } else {
            InstallLog.shared.add("预检：删除 FairPlay .sinf \(done.count)/\(sinf.count) 个 → \(done.prefix(6).joined(separator: "、"))\(done.count > 6 ? " …" : "")；SC_Info 其余 \(keep) 项保留")
        }
    }

    /// 打包成 IPA（流式 stored，几百 MB 不吃内存）。
    /// 打完必须自己把包读回来核对：Payload/、xxx.app/Info.plist、_CodeSignature/CodeResources 三样都在，
    /// 而且读回来的条目数和写进去的一致。少任何一样都算坏包，直接失败，绝不递给系统。
    static func pack(_ dir: URL, _ out: URL, level: Int32) -> Bool {
        yxqPackFailReason = ""
        // 大包（抖音 / 微信这类）最常见的失败是空间不够：解包一份 + 签名副本 + 输出 zip 同时在盘上。
        // 先把现场量出来，失败时不用猜。
        let free = ((try? FileManager.default.attributesOfFileSystem(forPath: dir.path))?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        var need: Int64 = 0
        var fileCount = 0
        if let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: []) {
            for case let u as URL in en {
                let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
                if rv?.isDirectory == true { continue }
                fileCount += 1
                need += Int64(rv?.fileSize ?? 0)
            }
        }
        InstallLog.shared.add("打包前：工作区 \(fileCount) 个文件 · 共 \(ByteCountFormatter.string(fromByteCount: need, countStyle: .file)) · 本机剩余 \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) · 压缩等级 \(level)")
        if free > 0, free < need {
            InstallLog.shared.add("打包前警告：剩余空间比工作区还小，deflate 需要额外临时空间，很可能写不完")
        }
        if packOnce(dir, out, level: level) { return true }
        // deflate 这条路失败时，退回不压缩再打一次。压缩临时文件、空间紧张这类问题都能绕开。
        if level > 0 {
            InstallLog.shared.add("打包失败，自动退回不压缩（stored）再试一次")
            try? FileManager.default.removeItem(at: out)
            if packOnce(dir, out, level: 0) {
                InstallLog.shared.add("打包：退回 stored 后成功")
                yxqPackFailReason = ""
                return true
            }
        }
        return false
    }

    private static func packOnce(_ dir: URL, _ out: URL, level: Int32) -> Bool {
        let written = yxq_zip_stream(dir.path, out.path, level)
        guard written == 0 else {
            let why = "写入返回 \(written)\(yxqZipLastError.isEmpty ? "" : " · \(yxqZipLastError)")"
            yxqPackFailReason = why
            InstallLog.shared.add("打包失败：" + why)
            return false
        }
        let raw = yxq_zip_list(out.path)
        let lines = raw.split(separator: "\n")
        let names = lines.map { String($0.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).first ?? "") }
        let hasPayload = names.contains { $0.hasPrefix("Payload/") }
        let hasInfo = names.contains { $0.hasPrefix("Payload/") && $0.hasSuffix(".app/Info.plist") }
        let hasCS = names.contains { $0.hasSuffix("_CodeSignature/CodeResources") }
        InstallLog.shared.add("打包：流式 \(level > 0 ? "deflate" : "stored") · 读回 \(names.count) 条 · Payload \(hasPayload ? "有" : "无") · Info.plist \(hasInfo ? "有" : "无") · CodeResources \(hasCS ? "有" : "无")")
        if hasPayload && hasInfo && hasCS && names.count > 1 { return true }
        var miss: [String] = []
        if !hasPayload { miss.append("Payload/") }
        if !hasInfo { miss.append("Info.plist") }
        if !hasCS { miss.append("_CodeSignature/CodeResources") }
        if names.count <= 1 { miss.append("条目数只有 \(names.count)") }
        InstallLog.shared.add("打包失败：缺 \(miss.joined(separator: "、"))，不递系统")
        yxqPackFailReason = "包里缺 \(miss.joined(separator: "、"))"
        InstallLog.shared.add("打包失败现场：读回前 6 条 → \(names.prefix(6).joined(separator: " | "))")
        // 缺 CodeResources 基本都是签名引擎没真正签上，把 .app 根目录摊开看
        if !hasCS {
            let payload = dir.appendingPathComponent("Payload")
            let apps = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil, options: [])) ?? []
            if let app = apps.first(where: { $0.pathExtension.lowercased() == "app" }) {
                let rootItems = (try? FileManager.default.contentsOfDirectory(atPath: app.path)) ?? []
                InstallLog.shared.add("打包失败现场：\(app.lastPathComponent) 根目录 \(rootItems.count) 项 → \(rootItems.prefix(24).joined(separator: " | "))")
                let info = Self.readInfo(app)
                var exe = app.lastPathComponent.replacingOccurrences(of: ".app", with: "")
                if let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
                   let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
                   let pl = any as? [String: Any],
                   let e = pl["CFBundleExecutable"] as? String, !e.isEmpty { exe = e }
                let exeURL = app.appendingPathComponent(exe)
                let ok = FileManager.default.fileExists(atPath: exeURL.path)
                let sz = ((try? FileManager.default.attributesOfItem(atPath: exeURL.path))?[.size] as? NSNumber)?.int64Value ?? 0
                InstallLog.shared.add("打包失败现场：CFBundleExecutable=\(exe) · 文件\(ok ? "在" : "不在") · \(sz) 字节 · 包 id=\(info.bundleId)")
            }
        }
        return false
    }
    static func readInfo(_ app: URL) -> (bundleId: String, version: String, name: String) {
        guard let d = try? Data(contentsOf: app.appendingPathComponent("Info.plist")),
              let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
              let pl = any as? [String: Any] else {
            return ("", "1.0", "")
        }
        let bid = pl["CFBundleIdentifier"] as? String ?? ""
        let ver = pl["CFBundleShortVersionString"] as? String ?? "1.0"
        let nm = (pl["CFBundleDisplayName"] as? String) ?? (pl["CFBundleName"] as? String) ?? ""
        return (bid, ver, nm)
    }
}

// MARK: - 本机安装（127.0.0.1 临时 HTTP 服务）

// MARK: - 本机安装（本机临时 HTTP 服务）
//
// 关键点（对照轻松签的做法）：点「安装」后 App 会退到后台，系统安装器这时才去拉 manifest。
// 普通 App 一进后台就被挂起，本地服务随之停摆，系统那边就报「无法连接 xxx」。
// 轻松签能装，是因为它在 Info.plist 里申明了 audio 后台模式，安装期间循环播放一段静音音频来保活。
// 这里同样做：安装期间播静音，让本地服务一直活着给系统下载。

final class InstallAudioKeeper {
    static let shared = InstallAudioKeeper()

    private var player: AVAudioPlayer?
    private var stopWork: DispatchWorkItem?

    /// 开始保活（默认保持 4 分钟，足够系统下载完一个包）
    func start(seconds: TimeInterval = 240) {
        DispatchQueue.main.async { [weak self] in self?.begin(seconds: seconds) }
    }

    private func begin(seconds: TimeInterval) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            let url = try Self.silentWav()
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1
            p.prepareToPlay()
            let started = p.play()
            player = p
            InstallLog.shared.add("静音保活：启动\(started ? "成功" : "失败")，isPlaying=\(p.isPlaying)，时长 \(String(format: "%.2f", p.duration))s")
        } catch {
            // 音频通道拿不到就算了，还有 beginBackgroundTask 兜一段
            InstallLog.shared.add("静音保活：失败 \(error.localizedDescription)")
        }
        stopWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.stop() }
        stopWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func stop() {
        stopWork?.cancel()
        stopWork = nil
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 现生成一段 2 秒静音 WAV，不依赖任何资源文件
    private static func silentWav() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("yxq_silence.wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let sampleRate: UInt32 = 8000
        let dataSize: UInt32 = sampleRate * 2
        var d = Data()
        func le32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func le16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); le32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); le32(16); le16(1); le16(1)
        le32(sampleRate); le32(sampleRate); le16(1); le16(8)
        d.append(contentsOf: Array("data".utf8)); le32(dataSize)
        d.append(Data(repeating: 128, count: Int(dataSize)))
        try d.write(to: url)
        return url
    }
}

// MARK: - 安装诊断日志
//
// 安装这条路涉及「App 进后台 → 系统安装器来取包」，出问题时手机上看不到任何中间状态。
// 这里把每一步记下来，回到 App 时自动弹出来，方便定位到底断在哪一环。

final class InstallLog {
    static let shared = InstallLog()

    private var lines: [String] = []
    private let lock = NSLock()
    private var attempted = false
    private var reportShown = false
    private var wentBackground = false
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.add("App 回到前台")
            self?.maybeShowReport()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { _ in
            InstallLog.shared.wentBackground = true
            InstallLog.shared.add("App 进入后台")
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification,
                                               object: nil, queue: .main) { _ in
            InstallLog.shared.add("App 失去活跃（一般是系统弹出安装确认）")
        }
    }

    func add(_ text: String) {
        let line = "\(formatter.string(from: Date()))  \(text)"
        lock.lock()
        lines.append(line)
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        lock.unlock()
        NSLog("[YXQInstall] %@", text)
    }

    func markAttempt() {
        attempted = true
        reportShown = false
    }

    var text: String {
        lock.lock(); defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }

    private func maybeShowReport() {
        guard attempted, !reportShown, wentBackground else { return }
        reportShown = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { InstallLogPresenter.present() }
    }
}

enum InstallLogPresenter {
    /// 随时可调用：签名 / 打包失败时直接把日志弹出来。
    /// 以前只有「装过一次且进过后台」才自动弹，签名阶段失败根本没有任何入口能看到日志。
    static func showNow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { present() }
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
              var top = window.rootViewController else { return nil }
        while let p = top.presentedViewController { top = p }
        return top
    }

    static func present() {
        guard let top = topViewController() else { return }
        guard !(top is InstallLogViewController) else { return }
        let vc = InstallLogViewController()
        vc.modalPresentationStyle = .pageSheet
        top.present(vc, animated: true)
    }
}

final class InstallLogViewController: UIViewController {
    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.text = "运行日志 · 签名 / 打包 / 安装"
        title.font = .systemFont(ofSize: 17, weight: .semibold)

        let copy = UIButton(type: .system)
        copy.translatesAutoresizingMaskIntoConstraints = false
        copy.setTitle("复制全部", for: .normal)
        copy.addAction(UIAction { [weak self] _ in
            UIPasteboard.general.string = InstallLog.shared.text
            self?.showToast("已复制")
        }, for: .touchUpInside)

        let close = UIButton(type: .system)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.setTitle("关闭", for: .normal)
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.text = InstallLog.shared.text
        textView.isEditable = false
        textView.alwaysBounceVertical = true
        textView.backgroundColor = .secondarySystemBackground
        textView.layer.cornerRadius = 10

        view.addSubview(title)
        view.addSubview(copy)
        view.addSubview(close)
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            copy.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            copy.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -16),
            textView.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            textView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
    }

    private func showToast(_ text: String) {
        AppState.shared.showToast(.init(text: text, isError: false))
    }
}

// MARK: - 本机安装证书（自建根 CA + 回环 HTTPS）
//
// 系统安装器（installd）要求 manifest 和 ipa 都走 HTTPS，且服务器证书必须是设备信任的。
// 回环地址申请不到公共证书，所以自带一套：根 CA 通过描述文件装进设备（并开启完全信任），
// 叶子证书只签给 127.0.0.1 / localhost，有效期十年，不需要联网续期。

enum LocalInstallCerts {
    static let p12Password = "yxq778899"

    private static let caBase64 = "MIIDTTCCAjWgAwIBAgIUd48k8Os+mJ3ye/kUmv9ZTGDmQjEwDQYJKoZIhvcNAQELBQAwPTElMCMGA1UEAwwcWWl4aWFuZ3FpYW4gTG9jYWwgSW5zdGFsbCBDQTEUMBIGA1UECgwLWWl4aWFuZ3FpYW4wHhcNMjYxMjAyMTUxNjEyWhcNMzYxMTMwMTUxNjEyWjA9MSUwIwYDVQQDDBxZaXhpYW5ncWlhbiBMb2NhbCBJbnN0YWxsIENBMRQwEgYDVQQKDAtZaXhpYW5ncWlhbjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAL3P7rPgzw/NNBP5ke6cDIBOopvIaB2FOpXmKInXoMVBxvoeCyxy0caGRdmHmVYEq6+AdEOwpUqQkB8xu0iHjkdyPLHwaxZV9tejHmOchctkA+8W06a3TuGSh+R1PrTWS80EyIA/NJG0h4H+LX5VVIDZdit8evMAq2T2hBrLdopCeULU2FOGXcIyqNxnnlxRfJGswxKDE6lKON0C74FA0d+5F3/0qN4N/xIN5BkBvd7I8cpzwUtw138sosnWBJm6dioHvdYZSIINvyjLiGZCSCku3OqrFD40OniZ0K9swbPZ5j7Vk7Fdd1OGMPvcstxXDmIRMosLU8nrqHA9zGgsgN8CAwEAAaNFMEMwEgYDVR0TAQH/BAgwBgEB/wIBADAOBgNVHQ8BAf8EBAMCAYYwHQYDVR0OBBYEFNbtFrAtvBW5dp19+UfcUKHD9U/2MA0GCSqGSIb3DQEBCwUAA4IBAQCGLhhCJqh8up+ad+SlioCn46Sms09MYCbgqCGPVOXTgcuJj4KK3jQmrHeiubI4CyWcTVNmR3RVNR/RyNNu+gNwL9vZaB+4L2D3Q2QqBpVVN9ydToOZgf82+QwS5Gsn8wKKU7ZRN4XE2+ArsC56kRScHbElhlxDy9Qp25LA/dc/32OTmiq5jm2a6OpvnCNC2SeLi7/fpgG7XMYHafnUl/9E20Sn4Q/0x6SxafIhxpw5fzGsanQ+YTko5VOQuE2dY/2nRnetctd9p6+lTC11Mu99qFI0313eELnz9cKOeG2B54HL8/UIGIb3uF1mzKeOCMRS8DcCv0Ved2vaTgnry9Jf"
    private static let leafBase64 = "MIIDUTCCAjmgAwIBAgIUX1uHPJNKeCs5KQ6m+wOrG9l+nNUwDQYJKoZIhvcNAQELBQAwPTElMCMGA1UEAwwcWWl4aWFuZ3FpYW4gTG9jYWwgSW5zdGFsbCBDQTEUMBIGA1UECgwLWWl4aWFuZ3FpYW4wHhcNMjYxMjAyMTUxNjEyWhcNMzYxMTMwMTUxNjEyWjAUMRIwEAYDVQQDDAkxMjcuMC4wLjEwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQCb9fUAPLsCO5siqRPQWFuFrUnvbCPA34TWI2O4JAChNrQi9RsCBdiiRvpbBwvmqfm+yqpVvmAP2VpCY22qhz83vJrjhkyZRgJ6Xj/LIsyEDy6vvswF80qSEkFe+hOF/QQFli9LhNpW9ngMGy60XKnaYm+4nx3Gnzb4dAT+Cr68nfinqvkpXz9C0jO6wEMri19h2tFiZKRI+46yYNpXIGiJnxGhFBXr6HUNH3dZJ0RehbO7g5+d251azRQOklO4roKrE4BLcYKIg0dXqkpe2i6LM+tfpKta8vpMDgGDVufpngYJEAer42gvEdghj6rIEniajnbrbZmg5Hbiu+ScAbgRAgMBAAGjcjBwMAwGA1UdEwEB/wQCMAAwGgYDVR0RBBMwEYcEfwAAAYIJbG9jYWxob3N0MBMGA1UdJQQMMAoGCCsGAQUFBwMBMA4GA1UdDwEB/wQEAwIFoDAfBgNVHSMEGDAWgBTW7RawLbwVuXadfflH3FChw/VP9jANBgkqhkiG9w0BAQsFAAOCAQEAc3NJ+L6khesx6aorL+kLfkP+07+/kAbla9MxqivNhK8IuuGNx6l8kk2kyyFTjawYZyRxedN7tYZdpA0phLurhfbh2IRUIa2TWtTrUUPCcNGF+tS+dVjclIjF08e/JcbRlgxOKaXQpeH7We2ZLynfD6Jjets7pbAC1EsCKSw1rmpPAzsSu6i/pslr5Ok+aSFSEDMuGGYxBdA4bk3QCQml8Trd0k/lAGRrVqzq/Wa8eIUFffre4D1k/AJ0xNh727K+zf6SB5/IpNtMVJXPKeG2cfkiL4KfTIs96A1Bo4czDMINyQuADdtnNOKW+0yQJYccENIJrnIvqLZlg4g8uv2WZw=="
    private static let p12Base64 = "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"

    static var caDER: Data { Data(base64Encoded: caBase64) ?? Data() }
    private static var leafDER: Data { Data(base64Encoded: leafBase64) ?? Data() }

    private static var cachedIdentity: SecIdentity?

    /// 从内置 p12 取出「证书 + 私钥」，给 TLS 监听用
    static func identity() -> SecIdentity? {
        if let cached = cachedIdentity { return cached }
        guard let p12 = Data(base64Encoded: p12Base64) else { return nil }
        var items: CFArray?
        let options: [String: Any] = [kSecImportExportPassphrase as String: p12Password]
        guard SecPKCS12Import(p12 as CFData, options as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]],
              let first = list.first,
              let raw = first[kSecImportItemIdentity as String] else { return nil }
        let identity = raw as! SecIdentity
        cachedIdentity = identity
        return identity
    }

    /// 设备是否已经信任这套证书（装完描述文件并打开「完全信任」才是 true）
    static func systemTrusted() -> Bool {
        guard let leaf = SecCertificateCreateWithData(nil, leafDER as CFData) else { return false }
        var trust: SecTrust?
        guard SecTrustCreateWithCertificates(leaf as CFTypeRef,
                                            SecPolicyCreateSSL(true, "127.0.0.1" as CFString),
                                            &trust) == errSecSuccess,
              let trust else { return false }
        var error: CFError?
        return SecTrustEvaluateWithError(trust, &error)
    }

    /// 给设备安装根证书用的描述文件
    static func mobileConfig() -> Data {
        let uuid1 = "A1B2C3D4-1111-4A2B-9C8D-000000000001"
        let uuid2 = "A1B2C3D4-1111-4A2B-9C8D-000000000002"
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>PayloadContent</key>
            <array>
                <dict>
                    <key>PayloadCertificateFileName</key>
                    <string>yixiangqian-local.cer</string>
                    <key>PayloadContent</key>
                    <data>\(caBase64)</data>
                    <key>PayloadDescription</key>
                    <string>艺祥签本机安装证书</string>
                    <key>PayloadDisplayName</key>
                    <string>艺祥签本机安装证书</string>
                    <key>PayloadIdentifier</key>
                    <string>com.yxqsign.local.ca</string>
                    <key>PayloadType</key>
                    <string>com.apple.security.root</string>
                    <key>PayloadUUID</key>
                    <string>\(uuid1)</string>
                    <key>PayloadVersion</key>
                    <integer>1</integer>
                </dict>
            </array>
            <key>PayloadType</key>
            <string>Configuration</string>
            <key>PayloadIdentifier</key>
            <string>com.yxqsign.local.profile</string>
            <key>PayloadUUID</key>
            <string>\(uuid2)</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
            <key>PayloadDisplayName</key>
            <string>艺祥签本机安装证书</string>
            <key>PayloadDescription</key>
            <string>安装后在 设置-通用-关于本机-证书信任设置 里打开完全信任，艺祥签才能本机安装 IPA</string>
            <key>PayloadOrganization</key>
            <string>艺祥签</string>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }
}

/// 只用来把根证书描述文件递给 Safari 的极简 HTTP 服务（描述文件本身不能走未受信任的 HTTPS）
final class TrustProfileServer {
    static let shared = TrustProfileServer()

    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    func startURL() -> URL? {
        if let l = listener, port != 0 {
            l.cancel()
            listener = nil
        }
        for candidate in UInt16(8890)...UInt16(8950) {
            guard let p = NWEndpoint.Port(rawValue: candidate) else { continue }
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: p)
            guard let l = try? NWListener(using: params) else { continue }
            var ready = false
            l.stateUpdateHandler = { (st: NWListener.State) in
                if case .ready = st { ready = true }
            }
            l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            l.start(queue: DispatchQueue.global(qos: .userInitiated))
            let deadline = Date().addingTimeInterval(2)
            while !ready && Date() < deadline { usleep(30_000) }
            if ready {
                listener = l
                port = candidate
                InstallLog.shared.add("证书安装页：http://127.0.0.1:\(candidate)/ca.mobileconfig")
                return URL(string: "http://127.0.0.1:\(candidate)/ca.mobileconfig")
            }
            l.cancel()
        }
        InstallLog.shared.add("证书安装页启动失败")
        return nil
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: DispatchQueue.global(qos: .userInitiated))
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            if path.contains("ca.mobileconfig") {
                let body = LocalInstallCerts.mobileConfig()
                let head = "HTTP/1.1 200 OK\r\nContent-Type: application/x-apple-aspen-config\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                    conn.send(content: body, completion: .contentProcessed { _ in conn.cancel() })
                })
            } else {
                let body = Data("艺祥签本机安装证书：/ca.mobileconfig".utf8)
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                    conn.send(content: body, completion: .contentProcessed { _ in conn.cancel() })
                })
            }
        }
    }
}

/// 自测时自己认自己的证书（只用于本机连通性检查，不参与系统安装）
final class LocalSelfCheckTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

/// 极简回环 HTTP 服务：直接用 BSD socket 绑 127.0.0.1 和 ::1。
/// 之前用 NWListener + requiredLocalEndpoint(loopback)，监听器有可能压根没起来，
/// 现象就是系统安装器「无法连接」、而日志里一条请求都没有。这里 bind 是否成功当场可见。
final class LoopbackHTTPServer {
    var manifestBody: ((_ host: String) -> Data)?
    var pageHTML: (() -> Data)?
    var ipaURLProvider: (() -> URL?)?
    var onRequest: ((String) -> Void)?

    private var fds: [Int32] = []
    private let lock = NSLock()
    private(set) var port: UInt16 = 0
    private(set) var requestCount = 0

    func start(from: UInt16, to: UInt16) -> UInt16? {
        stop()
        for p in from...to {
            var opened: [Int32] = []
            if let a = Self.listen4(p) { opened.append(a) }
            if let b = Self.listen6(p) { opened.append(b) }
            guard !opened.isEmpty else { continue }
            lock.lock()
            fds = opened
            port = p
            lock.unlock()
            for fd in opened { spawnAccept(fd) }
            InstallLog.shared.add("本地服务就绪 127.0.0.1:\(p)（含 ::1）")
            return p
        }
        return nil
    }

    func stop() {
        lock.lock()
        let list = fds
        fds = []
        port = 0
        lock.unlock()
        for fd in list { close(fd) }
    }

    // MARK: - 绑定

    private static func listen4(_ p: UInt16) -> Int32? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = p.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0, listen(fd, 32) == 0 else {
            InstallLog.shared.add("绑 127.0.0.1:\(p) 失败 errno=\(errno)")
            close(fd)
            return nil
        }
        return fd
    }

    private static func listen6(_ p: UInt16) -> Int32? {
        let fd = socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = p.bigEndian
        addr.sin6_addr = in6addr_loopback
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard rc == 0, listen(fd, 32) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    // MARK: - 收发

    private func spawnAccept(_ fd: Int32) {
        let t = Thread { [weak self] in
            while true {
                let cfd = accept(fd, nil, nil)
                if cfd < 0 {
                    if errno == EINTR { continue }
                    break
                }
                InstallLog.shared.add("新连接接入 #\((self?.requestCount ?? 0) + 1)")
                self?.serve(cfd)
            }
        }
        t.stackSize = 512 * 1024
        t.start()
    }

    private func serve(_ cfd: Int32) {
        var one: Int32 = 1
        setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var rt = timeval(tv_sec: 15, tv_usec: 0)
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &rt, socklen_t(MemoryLayout<timeval>.size))
        var st = timeval(tv_sec: 60, tv_usec: 0)
        setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &st, socklen_t(MemoryLayout<timeval>.size))
        defer { close(cfd) }

        lock.lock(); requestCount += 1; lock.unlock()

        var head = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 4096)
        while head.count < 65536 {
            let n = recv(cfd, &buf, buf.count, 0)
            if n <= 0 { return }
            head.append(contentsOf: buf[0..<n])
            if Self.hasHeaderEnd(head) { break }
        }
        guard !head.isEmpty else { return }

        let text = String(decoding: head, as: UTF8.self)
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else { return }
        let parts = first.split(separator: " ")
        let method = parts.isEmpty ? "GET" : String(parts[0]).uppercased()
        let path = parts.count > 1 ? String(parts[1]) : "/"
        var host = "localhost"
        var rangeStart = 0
        var rangeEnd: Int?
        for line in lines.dropFirst() {
            let low = line.lowercased()
            if low.hasPrefix("host:") {
                let v = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { host = String(v.split(separator: ":").first ?? "localhost") }
            } else if low.hasPrefix("range:") {
                let v = line.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""
                let pieces = v.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
                rangeStart = Int(pieces.first ?? "") ?? 0
                if pieces.count > 1 { rangeEnd = Int(pieces[1]) }
            }
        }
        onRequest?("\(method) \(path) host=\(host)")

        if path == "/" || path.hasPrefix("/?"), let page = pageHTML?() {
            let h = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.count)\r\nConnection: close\r\n\r\n"
            guard sendAll(cfd, Data(h.utf8)) else { return }
            if method != "HEAD" { _ = sendAll(cfd, page) }
            return
        }
        if path.contains("app.plist"), let body = manifestBody?(host) {
            let h = "HTTP/1.1 200 OK\r\nContent-Type: text/xml; charset=utf-8\r\nContent-Length: \(body.count)\r\nAccept-Ranges: bytes\r\nConnection: close\r\n\r\n"
            guard sendAll(cfd, Data(h.utf8)) else { return }
            if method != "HEAD" { _ = sendAll(cfd, body) }
            return
        }
        if path.contains("app.ipa"), let url = ipaURLProvider?() {
            sendFile(cfd, url: url, from: rangeStart, to: rangeEnd, headOnly: method == "HEAD")
            return
        }
        let body = Data("not found".utf8)
        let h = "HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        guard sendAll(cfd, Data(h.utf8)) else { return }
        _ = sendAll(cfd, body)
    }

    private static func hasHeaderEnd(_ b: [UInt8]) -> Bool {
        guard b.count >= 4 else { return false }
        var i = b.count - 4
        while i >= 0 {
            if b[i] == 13, b[i + 1] == 10, b[i + 2] == 13, b[i + 3] == 10 { return true }
            i -= 1
        }
        return false
    }

    private func sendAll(_ fd: Int32, _ data: Data) -> Bool {
        let total = data.count
        if total == 0 { return true }
        var sent = 0
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.baseAddress else { return false }
            while sent < total {
                let n = send(fd, base.advanced(by: sent), total - sent, 0)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    private func sendFile(_ cfd: Int32, url: URL, from: Int, to: Int?, headOnly: Bool) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let total = (attrs[.size] as? NSNumber)?.intValue, total > 0 else { return }
        let start = max(0, min(from, total - 1))
        let end = max(start, min(to ?? (total - 1), total - 1))
        let length = end - start + 1
        let partial = start > 0 || to != nil
        var h = "HTTP/1.1 \(partial ? "206 Partial Content" : "200 OK")\r\n"
        h += "Content-Type: application/octet-stream\r\n"
        h += "Content-Length: \(length)\r\n"
        h += "Accept-Ranges: bytes\r\n"
        if partial { h += "Content-Range: bytes \(start)-\(end)/\(total)\r\n" }
        h += "Connection: close\r\n\r\n"
        InstallLog.shared.add("开始发送 IPA：\(length)/\(total) 字节，Range=\(partial ? "有" : "无")")
        guard sendAll(cfd, Data(h.utf8)) else { return }
        if headOnly { return }
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        _ = lseek(fd, off_t(start), SEEK_SET)
        var left = length
        var sentTotal = 0
        var chunk = [UInt8](repeating: 0, count: 256 * 1024)
        while left > 0 {
            let want = min(left, chunk.count)
            let n = read(fd, &chunk, want)
            if n <= 0 { break }
            var sent = 0
            var broken = false
            while sent < n {
                let w = chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
                    send(cfd, raw.baseAddress!.advanced(by: sent), n - sent, 0)
                }
                if w <= 0 { broken = true; break }
                sent += w
            }
            sentTotal += sent
            if broken { break }
            left -= n
        }
        if left == 0 && sentTotal == length {
            InstallLog.shared.add("IPA 发送完成：\(sentTotal)/\(length) 字节")
        } else {
            InstallLog.shared.add("IPA 发送中断：已发 \(sentTotal)/\(length) 字节（对端提前断开）")
        }
    }
}

final class LocalInstallServer {
    static let shared = LocalInstallServer()

    private let server = LoopbackHTTPServer()
    private let tls = TLSInstallServer()
    private var ipaURL: URL?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private(set) var port: UInt16 = 0
    /// https 回环端口（通道 A）
    private(set) var tlsPort: UInt16 = 0
    /// 本机 http 端口（通道 B 递包用）
    private(set) var httpPort: UInt16 = 0
    /// 最终选中的 itms 安装链接
    private(set) var directURL: URL?
    private var bundleId = "com.yxqsign.signed"
    private var version = "1.0"
    private var title = "应用"

    /// 起本机服务，准备两条安装通道（哪条通走哪条）：
    /// A 本机 https 回环：lh.yixsc.cn 的真证书打在 127.0.0.1 上，清单和包都在手机里跑；
    /// B 兜底：清单由 sign.yixsc.cn/plist.php 现生成（几百字节 XML，不存包），包仍然是 http://127.0.0.1 本机回环。
    /// 点安装后 App 会进后台，所以同时开静音保活，别让本地服务被系统挂起。
    func installLinks(ipa: URL, bundleId: String, version: String, title: String) -> (local: URL?, lan: URL?) {
        ipaURL = ipa
        self.bundleId = bundleId
        self.version = version
        self.title = title

        tls.ipaURL = { [weak self] in self?.ipaURL }
        tls.bundleId = bundleId
        tls.version = version
        tls.title = title
        tls.onLog = { text in InstallLog.shared.add(text) }
        if let tp = tls.start(from: 8710, to: 8730) {
            tlsPort = tp
        } else {
            InstallLog.shared.add("本机 https 回环没起来，走清单兜底")
        }

        server.ipaURLProvider = { [weak self] in self?.ipaURL }
        server.onRequest = { text in InstallLog.shared.add("本机请求 \(text)") }
        let httpFrom: UInt16 = tlsPort == 0 ? 8710 : 8740
        let httpTo: UInt16 = httpFrom + 40
        if let hp = server.start(from: httpFrom, to: httpTo) {
            httpPort = hp
        } else {
            InstallLog.shared.add("本机 http 服务没起来：\(httpFrom)-\(httpTo)")
        }

        keepAlive()
        InstallAudioKeeper.shared.start()
        return (nil, nil)
    }

    /// 本机安装页：Safari 里点「安装」按钮，系统才会弹安装确认
    private static func makePage(host: String, port: UInt16, title: String) -> Data {
        let link = "itms-services://?action=download-manifest&url=http://\(host):\(port)/app.plist"
        let html = """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
        <title>安装 \(title)</title>
        <style>
        body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;margin:0;padding:32px 20px;background:#0b0b0f;color:#f2f2f7;text-align:center}
        h2{font-size:19px;margin:0 0 10px;font-weight:600}
        p{color:#8e8e93;font-size:13px;line-height:1.75;margin:0}
        a.btn{display:block;margin:28px auto 16px;max-width:320px;padding:15px 0;border-radius:14px;
        background:#3b82f6;color:#fff;text-decoration:none;font-size:17px;font-weight:600}
        </style></head><body>
        <h2>准备安装 \(title)</h2>
        <p>点下面的按钮，系统会问「是否安装」，选「安装」即可。<br>安装期间请不要退出本页。</p>
        <a class="btn" href="\(link)">安装</a>
        <p>装好后回到桌面查看进度</p>
        </body></html>
        """
        return Data(html.utf8)
    }

    /// 本机 Wi-Fi 的 IPv4 地址（系统安装器能直接访问，不需要任何服务器）
    static func wifiIPv4() -> String? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let head = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var found: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = head
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            if let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                let name = String(cString: cur.pointee.ifa_name)
                if name == "en0" || name == "en1" || name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if ip.hasPrefix("192.") || ip.hasPrefix("10.") || ip.hasPrefix("172.") {
                            found = ip
                            break
                        }
                        if found == nil { found = ip }
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return found
    }

    /// 拉起系统安装前自测：先试通道 A（本机 https 回环），不通再试通道 B（清单服务 + 本机 ipa）。
    /// 选中的链接写进 directURL，调用方直接打开它，别再自己拼。
    func selfCheck(host: String = LHInstallCert.host, completion: @escaping (Bool) -> Void) {
        if tlsPort != 0 {
            let manifest = "https://\(LHInstallCert.host):\(tlsPort)/app.plist"
            probe(manifest, timeout: 6) { [weak self] ok in
                guard let self else { completion(false); return }
                if ok {
                    self.directURL = self.itms(manifest)
                    InstallLog.shared.add("清单自检通过：本机回环 https")
                    DispatchQueue.main.async { completion(true) }
                } else {
                    InstallLog.shared.add("本机回环 https 不通（lh.yixsc.cn 没指到 127.0.0.1 就会这样），改走清单服务")
                    self.checkPlistFallback(completion)
                }
            }
        } else {
            checkPlistFallback(completion)
        }
    }

    /// 通道 B：清单由 sign.yixsc.cn 现生成，ipa 仍走本机 http://127.0.0.1
    private func checkPlistFallback(_ completion: @escaping (Bool) -> Void) {
        guard httpPort != 0, let manifest = plistServiceURL() else {
            InstallLog.shared.add("两条安装通道都不可用")
            completion(false)
            return
        }
        probe(manifest.absoluteString, timeout: 12) { [weak self] ok in
            guard let self else { completion(false); return }
            guard ok else {
                InstallLog.shared.add("清单自检失败：两条路都不通")
                DispatchQueue.main.async { completion(false) }
                return
            }
            self.directURL = self.itms(manifest.absoluteString)
            InstallLog.shared.add("清单自检通过：sign.yixsc.cn 清单 + 本机 ipa")
            DispatchQueue.main.async { completion(true) }
        }
    }

    private func plistServiceURL() -> URL? {
        let payload = "http://127.0.0.1:\(httpPort)/app.ipa"
        var comps = URLComponents(string: "https://sign.yixsc.cn/plist.php")
        comps?.queryItems = [
            URLQueryItem(name: "k", value: "yxq-lh-2026-12"),
            URLQueryItem(name: "u", value: payload),
            URLQueryItem(name: "b", value: bundleId),
            URLQueryItem(name: "v", value: version),
            URLQueryItem(name: "n", value: title)
        ]
        return comps?.url
    }

    private func itms(_ manifest: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = manifest.addingPercentEncoding(withAllowedCharacters: allowed) ?? manifest
        return URL(string: "itms-services://?action=download-manifest&url=\(encoded)")
    }

    private func probe(_ urlString: String, timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        guard let u = URL(string: urlString) else {
            completion(false)
            return
        }
        var req = URLRequest(url: u)
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { data, resp, error in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let len = data?.count ?? 0
            if let error {
                InstallLog.shared.add("自检失败 \(u.host ?? "?"):\(u.port ?? 0)：\(error.localizedDescription)")
            } else {
                InstallLog.shared.add("自检 \(u.host ?? "?"):\(u.port ?? 0) 状态=\(code) 长度=\(len)")
            }
            completion(code == 200 && len > 40)
        }.resume()
    }

    func stop() {
        server.stop()
        tls.stop()
        endBackground()
    }

    /// 安装过程中保持后台存活，否则 App 一退到后台服务就被挂起，系统拉取 manifest 会失败
    private func keepAlive() {
        endBackground()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "yxq.local.install") { [weak self] in
            self?.endBackground()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 240) { [weak self] in self?.endBackground() }
    }

    private func endBackground() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    private static func makeManifest(host: String, port: UInt16, bundleId: String, version: String, title: String) -> Data {
        let dict: [String: Any] = [
            "items": [[
                "assets": [["kind": "software-package",
                            "url": "http://\(host):\(port)/app.ipa"]],
                "metadata": ["bundle-identifier": bundleId,
                             "bundle-version": version,
                             "kind": "software",
                             "title": title]
            ]]
        ]
        return (try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)) ?? Data()
    }
}
// MARK: - 本机直接安装（系统安装服务，失败再退回本地 HTTP）

/// 别的签名工具「点一下直接装」走的是系统安装服务：把签好的 IPA 交给 installd，
/// 由系统自己装，不开 127.0.0.1 临时服务，也不经过任何服务器。
/// 这里先走这条路；系统不让用（不同机型 / 证书策略不同）再退回本地 HTTP + itms-services。
final class DeviceInstaller {
    static let shared = DeviceInstaller()

    private var pending: (ipa: URL, bundleId: String, version: String, title: String, completion: (Outcome) -> Void)?

    private init() {
        // 用户去设置里装完证书、打开完全信任回到 App 时，自动把刚才那次安装接上
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.resumeIfReady()
        }
    }

    private func resumeIfReady() {
        guard let task = pending, LocalInstallCerts.systemTrusted() else { return }
        pending = nil
        InstallLog.shared.add("证书已信任，自动继续安装")
        install(ipa: task.ipa, bundleId: task.bundleId, version: task.version,
                title: task.title, completion: task.completion)
    }

    enum Outcome {
        /// 已交给系统，安装进度由系统弹窗显示
        case started
        /// 需要打开这些 itms-services 链接来装（回环地址）
        case ota([String])
        /// 系统还没信任本机安装证书，需要先装描述文件
        case needCA
        /// 两条路都不通，附带原因
        case failed(String)
    }

    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    func install(ipa: URL,
                 bundleId: String,
                 version: String,
                 title: String,
                 completion: @escaping (Outcome) -> Void) {
        let finish: (Outcome) -> Void = { o in DispatchQueue.main.async { completion(o) } }
        DispatchQueue.main.async { self.keepAlive() }
        InstallLog.shared.markAttempt()
        InstallLog.shared.add("开始安装：\(ipa.lastPathComponent)")

        // 1) 先走系统安装服务（轻松签就是这条）：把 IPA 直接交给 installd，不开端口、不经过任何服务器。
        //    接口不存在或没有权限时不会抛异常（ObjC 层已用 @try 包住），失败再退回本地 OTA。
        DispatchQueue.global(qos: .userInitiated).async {
            let ipaSize = (try? FileManager.default.attributesOfItem(atPath: ipa.path)[.size] as? Int) ?? 0
            let free = Self.freeBytes()
            InstallLog.shared.add("安装包 \(Self.sizeText(ipaSize))，可用空间 \(Self.sizeText(Int(free)))")
            InstallLog.shared.add("签名检查：\(LocalSigner.isSigned(ipa) ? "已签名" : "没有签名，系统装完会收走图标")")
            if ipaSize > 0, free > 0, free < Int64(ipaSize) * 2 {
                InstallLog.shared.add("空间偏紧：装这个包最好留出两倍以上空间，否则安装完会被系统回收")
            }
            // 大包不再多解压一份（1GB 的包解压再吃一倍空间，很容易把安装挤失败），直接走清单 + 本机回环
            var appPath: String?
            if ipaSize < 600 * 1024 * 1024 {
                appPath = Self.unpackAppPath(ipa)
                InstallLog.shared.add("解压 .app：\(appPath ?? "失败")")
            } else {
                InstallLog.shared.add("大包跳过解压，直接走清单安装")
            }
            defer { if let appPath { Self.removeUnpacked(appPath) } }
            var sysErr: NSString?
            let handed = appPath != nil ? YXQSystemInstall(ipa.path, appPath, &sysErr) : false
            InstallLog.shared.add("系统安装服务：\(handed ? "已接受" : "失败") \(handed ? "" : (sysErr as String? ?? ""))")
            if handed {
                DispatchQueue.main.async {
                    LocalInstallServer.shared.stop()
                    InstallAudioKeeper.shared.stop()
                }
                finish(.started)
                return
            }
            let sysReason = (sysErr as String?) ?? "未知"

            // 2) 退回本机临时 HTTP 服务（回环 + itms-services，轻松签就是这条）
            //    manifest 里的 Bundle ID / 版本必须和 ipa 里的一致，否则下载完装不上
            var meta = Self.appMeta(appPath)
            if meta.bundleId == nil || meta.version == nil {
                let info = LocalSigner.bundleInfo(ipa)
                if meta.bundleId == nil, !info.bundleId.isEmpty { meta.bundleId = info.bundleId }
                if meta.version == nil, !info.version.isEmpty { meta.version = info.version }
                if meta.name == nil, !info.name.isEmpty { meta.name = info.name }
            }
            InstallLog.shared.add("应用信息：\(meta.bundleId ?? "?") \(meta.version ?? "?") \(meta.name ?? "?")")
            DispatchQueue.main.async {
                _ = LocalInstallServer.shared.installLinks(ipa: ipa,
                                                           bundleId: meta.bundleId ?? bundleId,
                                                           version: meta.version ?? version,
                                                           title: meta.name ?? title)
                LocalInstallServer.shared.selfCheck { ok in
                    if ok, let url = LocalInstallServer.shared.directURL {
                        InstallLog.shared.add("安装链接=\(url.absoluteString)")
                        finish(.ota([url.absoluteString]))
                    } else {
                        finish(.failed("本机安装通道没起来（系统接口原因：\(sysReason)）"))
                    }
                }
            }
        }
    }

    /// 剩余可用空间（系统建议值），安装大包前用来提示
    private static func freeBytes() -> Int64 {
        let url = FileManager.default.temporaryDirectory
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    private static func sizeText(_ bytes: Int) -> String {
        let b = Double(max(0, bytes))
        if b >= 1024 * 1024 * 1024 { return String(format: "%.2f GB", b / 1024 / 1024 / 1024) }
        if b >= 1024 * 1024 { return String(format: "%.1f MB", b / 1024 / 1024) }
        return String(format: "%.0f KB", b / 1024)
    }

    /// 装完把临时解压目录删掉，1GB 级的包不解压腾出空间
    private static func removeUnpacked(_ appPath: String) {
        let dir = ((appPath as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        guard dir.contains("yxq-install-") else { return }
        try? FileManager.default.removeItem(atPath: dir)
    }

    /// 从解压出来的 .app 读真实 Bundle ID / 版本 / 名称，manifest 元数据必须和包内一致
    private static func appMeta(_ appPath: String?) -> (bundleId: String?, version: String?, name: String?) {
        guard let appPath else { return (nil, nil, nil) }
        let plist = (appPath as NSString).appendingPathComponent("Info.plist")
        guard let d = FileManager.default.contents(atPath: plist),
              let obj = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
              let dict = obj as? [String: Any] else {
            return (nil, nil, nil)
        }
        let bid = dict["CFBundleIdentifier"] as? String
        let ver = (dict["CFBundleShortVersionString"] as? String) ?? (dict["CFBundleVersion"] as? String)
        let name = (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String)
        return (bid, ver, name)
    }

    /// 把签好的 ipa 解压到临时目录，取出 Payload/xxx.app —— 系统安装服务也能直接吃 .app 目录
    private static func unpackAppPath(_ ipa: URL) -> String? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yxq-install-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard yxq_unzip(ipa.path, dir.path) == 0 else { return nil }
        let payload = dir.appendingPathComponent("Payload")
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: payload.path) else { return nil }
        for name in items where name.hasSuffix(".app") {
            return payload.appendingPathComponent(name).path
        }
        return nil
    }

    /// 安装期间别让 App 被挂起（本地服务要一直活着给系统下载）
    private func keepAlive() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "yxq.install") { [weak self] in
            self?.endKeepAlive()
        }
    }

    private func endKeepAlive() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    /// 引导用户安装本机安装证书（根 CA 描述文件）
    static func presentTrustGuide() {
        let url = TrustProfileServer.shared.startURL()
        guard let top = InstallLogPresenter.topViewController() else { return }
        let alert = UIAlertController(
            title: "装一次本机安装证书",
            message: """
            系统安装器只接受 HTTPS，并且证书要被这台设备信任，所以第一次要先装一张本机证书（十年有效，只签给 127.0.0.1，不联网、不经过服务器）。

            顺序：下载描述文件 → 设置里安装（输锁屏密码）→ 打开证书信任 → 回到这里会自动继续安装。
            """,
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "下载描述文件", style: .default) { _ in
            if let url {
                UIApplication.shared.open(url)
                InstallLog.shared.add("打开证书安装页 \(url.absoluteString)")
            } else {
                InstallLog.shared.add("证书安装页没起来")
            }
        })
        alert.addAction(UIAlertAction(title: "打开信任设置", style: .default) { _ in
            Self.openSettings("App-Prefs:root=General&path=About/CertificateTrustSettings")
        })
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        top.present(alert, animated: true)
    }

    /// 直接跳到系统设置里的对应页面（装完描述文件后不用一层层点）
    static func openSettings(_ raw: String) {
        guard let url = URL(string: raw) else { return }
        UIApplication.shared.open(url, options: [:]) { ok in
            if !ok {
                // 新系统可能禁用了私有 scheme，退回设置首页
                if let home = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(home)
                }
            }
        }
    }
}

// MARK: - 获取本机 UDID（本地临时描述文件 + 回传）

final class UdidFetcher: ObservableObject {
    static let shared = UdidFetcher()

    @Published private(set) var udid: String = UserDefaults.standard.string(forKey: "yxq.udid") ?? ""
    @Published private(set) var extras: String = UserDefaults.standard.string(forKey: "yxq.udid.info") ?? ""
    /// 描述文件回传的机型标识（如 iPhone17,1）和序列号，设备本机读不到时用它们兜底
    @Published private(set) var product: String = UserDefaults.standard.string(forKey: "yxq.udid.product") ?? ""
    @Published private(set) var serial: String = UserDefaults.standard.string(forKey: "yxq.udid.serial") ?? ""
    @Published private(set) var running = false

    private var listener: NWListener?
    private var port: UInt16 = 0
    private var config = Data()
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var bgRenew = 0
    private var token = ""
    private var installURL = ""
    private var profileURL = ""
    private var pollTask: Task<Void, Never>?
    /// 监听和收包都放在独立队列上：去「设置」装描述文件时 App 进后台，主队列会被压住，
    /// 放主队列上就收不到系统发来的回传。芒果签也是独立线程跑本地服务。
    private let queue = DispatchQueue(label: "yxq.udid.server", qos: .userInitiated)

    private init() {}

    func save(_ value: String, info: String = "", product newProduct: String = "", serial newSerial: String = "") {
        udid = value
        UserDefaults.standard.set(value, forKey: "yxq.udid")
        NotificationCenter.default.post(name: .yxqUdidUpdated, object: value)
        if !newProduct.isEmpty {
            product = newProduct
            UserDefaults.standard.set(newProduct, forKey: "yxq.udid.product")
        }
        if !newSerial.isEmpty {
            serial = newSerial
            UserDefaults.standard.set(newSerial, forKey: "yxq.udid.serial")
        }
        let merged = [newProduct, newSerial].filter { !$0.isEmpty }.joined(separator: " · ")
        if !merged.isEmpty {
            extras = merged
            UserDefaults.standard.set(merged, forKey: "yxq.udid.info")
        } else if !info.isEmpty {
            extras = info
            UserDefaults.standard.set(info, forKey: "yxq.udid.info")
        }
    }

    /// 起本地服务并返回 Safari 要打开的 mobileconfig 地址
    /// 描述文件的回传地址指向本机 127.0.0.1，装完直接把 UDID 交给 App，不经过服务器
    func start() -> URL? {
        if let l = listener, running {
            l.cancel()
            listener = nil
        }
        for candidate in UInt16(8800)...UInt16(8890) {
            guard let p = NWEndpoint.Port(rawValue: candidate),
                  let l = try? NWListener(using: .tcp, on: p) else { continue }
            var ready = false
            let readyLock = NSLock()
            l.stateUpdateHandler = { (st: NWListener.State) in
                if case .ready = st { readyLock.lock(); ready = true; readyLock.unlock() }
            }
            l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            l.start(queue: queue)
            let deadline = Date().addingTimeInterval(2)
            var isReady = false
            while !isReady && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
                readyLock.lock(); isReady = ready; readyLock.unlock()
            }
            if isReady {
                listener = l
                port = candidate
                running = true
                token = Self.makeToken()
                // 关键：回传地址指向本机，装完描述文件系统直接把 UDID POST 到这里
                installURL = "http://127.0.0.1:\(candidate)/udid"
                profileURL = "/udid.mobileconfig"
                config = Self.makeProfile(endpoint: installURL)
                keepAlive()
                return URL(string: "http://127.0.0.1:\(candidate)/")
            }
            l.cancel()
        }
        return nil
    }

    /// 获取 UDID 全程本地：本机起服务 → Safari 下载描述文件 → 设置里安装 → 系统把 UDID POST 回本机
    /// → 本机用 301 跳转把 App 拉起来。任何系统都不走服务器，和签名、安装一样留在本机完成。
    func beginFetch() -> URL? {
        return start()
    }

    /// 直接给 Safari 的描述文件地址：打开即弹「此网站正尝试下载一个配置描述文件」，
    /// 不用再在落地页上多点一次（对齐芒果签：进页面就自动开始下载）。
    func directProfileURL() -> URL? {
        guard running, port > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/udid.mobileconfig")
    }

    /// 系统设置里的「已下载描述文件 / VPN与设备管理」。
    /// 芒果签用的就是这两条私有 scheme，先试 App-prefs 再退 prefs，最后退设置首页。
    static func openProfileSettings() {
        let candidates = [
            "App-prefs:root=General&path=ManagedConfigurationList",
            "prefs:root=General&path=ManagedConfigurationList",
            "App-Prefs:root=General&path=ManagedConfigurationList",
            UIApplication.openSettingsURLString,
        ]
        tryOpenSettings(candidates, index: 0)
    }

    private static func tryOpenSettings(_ list: [String], index: Int) {
        guard index < list.count, let u = URL(string: list[index]) else { return }
        UIApplication.shared.open(u, options: [:]) { ok in
            if !ok { tryOpenSettings(list, index: index + 1) }
        }
    }

    /// 完整获取流程（对齐芒果签）：确认弹窗 → 直接下载描述文件 → 自动跳设置 → 装完 301 拉回 App。
    /// 系统限制自动跳转时，用户还能在弹窗里手动点「打开设置」。
    func presentFetchFlow() {
        guard let top = InstallLogPresenter.topViewController() else { return }
        let ask = UIAlertController(
            title: "获取本机 UDID",
            message: """
            接下来：
            ① 打开 Safari 并直接弹出「此网站正尝试下载一个配置描述文件」→ 点「允许」
            ② 自动跳到「设置」→ 点已下载的描述文件 → 安装 → 输锁屏密码 → 再点安装
            ③ 装完自动跳回艺祥签，UDID 直接填好

            全程在本机完成，不经过服务器。描述文件只读 UDID，拿到后可随时删除。
            """,
            preferredStyle: .alert)
        ask.addAction(UIAlertAction(title: "开始", style: .default) { [weak self] _ in
            self?.runFetchFlow()
        })
        ask.addAction(UIAlertAction(title: "取消", style: .cancel))
        top.present(ask, animated: true)
    }

    private func runFetchFlow() {
        guard beginFetch() != nil else {
            InstallLog.shared.add("获取 UDID：本机服务没起来")
            Self.plainAlert("本机服务没起来", "请稍后重试，或先重启一次 App。")
            return
        }
        InstallLog.shared.add("获取 UDID：本机服务已就绪 127.0.0.1:\(port)，开始下载描述文件")
        // 直接打开描述文件地址，Safari 立刻弹下载提示，不用再点一次
        if let direct = directProfileURL() {
            UIApplication.shared.open(direct)
        }
        // Safari 到前台后 App 会进后台，keepAlive 已经在 start() 里申请过；
        // 隔几秒把「设置」顶到前台，省掉用户手动切 App 这一步。
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            guard self.udid.isEmpty else { return }
            InstallLog.shared.add("获取 UDID：自动跳转到设置 → VPN与设备管理")
            Self.openProfileSettings()
        }
        // 自动跳转被系统拦下时的兜底：回到 App 后给一个手动入口
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            guard let self, self.udid.isEmpty,
                  UIApplication.shared.applicationState == .active else { return }
            self.presentInstallHint()
        }
    }

    /// 「是否允许艺祥签打开设置」这一层询问，自动跳转失败时用它兜底
    func presentInstallHint() {
        guard let top = InstallLogPresenter.topViewController() else { return }
        let a = UIAlertController(
            title: "去设置里安装描述文件",
            message: "描述文件已经下载好了。打开「设置 → 已下载描述文件 / 通用 → VPN与设备管理」，点安装并输入锁屏密码，装完会自动跳回艺祥签。",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "打开设置", style: .default) { _ in
            Self.openProfileSettings()
        })
        a.addAction(UIAlertAction(title: "重新下载", style: .default) { [weak self] _ in
            if let u = self?.directProfileURL() { UIApplication.shared.open(u) }
        })
        a.addAction(UIAlertAction(title: "稍后", style: .cancel))
        top.present(a, animated: true)
    }

    static func plainAlert(_ title: String, _ message: String) {
        guard let top = InstallLogPresenter.topViewController() else { return }
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "知道了", style: .default))
        top.present(a, animated: true)
    }

    /// UDID 形态：老设备 40 位十六进制，A12 及以后是 00008xxx-xxxxxxxxxxxxxxxx（25 位带一个连字符）
    static func looksLikeUDID(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count == 40, t.allSatisfy({ $0.isHexDigit }) { return true }
        if t.count == 25, t.filter({ $0 == "-" }).count == 1 { return true }
        return false
    }

    /// 已导入证书的描述文件里就带着被授权设备的 UDID 清单，只有一台时基本就是本机。
    /// 芒果签也是这么干的（refreshUDIDFromEmbeddedProvision），完全不用装描述文件、不用联网。
    func candidatesFromCerts() -> [String] {
        var set = Set<String>()
        // 直接扫沙盒里的描述文件自行解析，不碰 LocalCertStore 的主线程隔离接口
        let dir = LocalCertStore.certsDir
        let all = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for u in all where u.pathExtension.lowercased() == "mobileprovision" {
            guard let data = try? Data(contentsOf: u) else { continue }
            guard let s = data.range(of: Data("<?xml".utf8)),
                  let e = data.range(of: Data("</plist>".utf8)),
                  s.lowerBound < e.upperBound else { continue }
            let plist = data.subdata(in: s.lowerBound..<e.upperBound)
            guard let obj = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil),
                  let dict = obj as? [String: Any],
                  let devices = dict["ProvisionedDevices"] as? [String] else { continue }
            for d in devices where Self.looksLikeUDID(d) {
                set.insert(d.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return Array(set).sorted()
    }

    /// 描述文件里只有一台设备时直接认定为本机；多台时不猜，交给界面让用户选
    @discardableResult
    func readFromCerts() -> Bool {
        let list = candidatesFromCerts()
        guard list.count == 1, let one = list.first else { return false }
        save(one, info: "来自已导入证书的描述文件")
        InstallLog.shared.add("获取 UDID：从已导入证书的描述文件直接读到 \(one)")
        return true
    }

    /// 已停用：获取 UDID 一律本机完成，不经服务器。保留函数壳只为兼容旧调用点，永远返回 nil。
    func startRemote() -> URL? {
        return nil
    }

    private func startRemoteLegacy() -> URL? {
        stop()
        guard let userToken = APIClient.shared.token, !userToken.isEmpty else { return nil }
        token = Self.makeToken()
        let base = AppEnv.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        installURL = "\(base)/udid_post.php?token=\(token)&u=\(userToken)"
        profileURL = "\(base)/udid/profile.mobileconfig?token=\(token)&u=\(userToken)"
        running = true
        startPolling()
        keepAlive()
        return URL(string: "\(base)/udid/install?token=\(token)&u=\(userToken)")
    }

    private static func makeToken() -> String {
        let hex = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        return String(hex.prefix(24))
    }

    /// 手机在「设置」里装描述文件时 App 会被挂起，所以 UDID 由服务器中转，回来再轮询取
    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            // 描述文件安装可能要几分钟；不要因为本机已有旧 UDID 就提前退出。
            for _ in 0..<600 {
                if Task.isCancelled { return }
                if await self?.refreshRemote() == true { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    @discardableResult
    func refreshRemote() async -> Bool {
        guard !token.isEmpty else { return false }
        let base = AppEnv.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/udid_get.php?token=\(token)") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let id = obj["udid"] as? String, !id.isEmpty else { return false }
        let product = obj["product"] as? String ?? ""
        let serial = obj["serial"] as? String ?? ""
        let info = [product, obj["version"] as? String ?? "", serial]
            .compactMap { $0 }.joined(separator: " · ")
        await MainActor.run {
            self.save(id, info: info, product: product, serial: serial)
            UIPasteboard.general.string = id
            self.endKeepAlive()
            self.pollTask?.cancel()
        }
        return true
    }

    /// 跳去 Safari / 设置后 App 会进后台，申请后台时间让本地服务继续收 UDID。
    /// 单次只有 ~30 秒，装描述文件经常不止；到期就续一段，最多续 12 次（约 6 分钟）。
    private func keepAlive() {
        endKeepAlive()
        bgRenew = 0
        armBackgroundTask()
    }

    private func armBackgroundTask() {
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "yxq-udid") { [weak self] in
            guard let self else { return }
            self.endKeepAlive()
            guard self.udid.isEmpty, self.running, self.bgRenew < 12 else { return }
            self.bgRenew += 1
            self.armBackgroundTask()
        }
    }

    private func endKeepAlive() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
        endKeepAlive()
    }

    private static func makeProfile(endpoint: String) -> Data {
        let uuid = UUID().uuidString
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>PayloadContent</key>
            <dict>
                <key>URL</key>
                <string>\(endpoint)</string>
                <key>DeviceAttributes</key>
                <array>
                    <string>UDID</string>
                    <string>PRODUCT</string>
                    <string>VERSION</string>
                    <string>SERIAL</string>
                </array>
            </dict>
            <key>PayloadOrganization</key>
            <string>艺祥签</string>
            <key>PayloadDisplayName</key>
            <string>查询设备UDID</string>
            <key>PayloadDescription</key>
            <string>本文件仅用来获取设备 UDID，安装完可随时删除。</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
            <key>PayloadUUID</key>
            <string>\(uuid)</string>
            <key>PayloadIdentifier</key>
            <string>com.yxqsign.udid</string>
            <key>PayloadType</key>
            <string>Profile Service</string>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }

    /// 系统回传的是 **二进制 PKCS#7（DER）**，不是纯文本。
    /// 之前这里把整包按 UTF-8 解码，二进制必然解码失败 → 请求行都拿不到 → 连接被直接关掉，
    /// 设置里就报「无效的描述文件」。现在全程按字节处理，并且按 Content-Length 收满再解析。
    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveRequest(conn, buffer: Data())
    }

    private func receiveRequest(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let data, !data.isEmpty { buf.append(data) }

            guard let sep = buf.range(of: Data("\r\n\r\n".utf8)) else {
                if isComplete || error != nil || buf.count > 262144 { conn.cancel(); return }
                self.receiveRequest(conn, buffer: buf)
                return
            }

            let headText = String(decoding: buf.subdata(in: buf.startIndex..<sep.lowerBound), as: UTF8.self)
            let lines = headText.components(separatedBy: "\r\n")
            let firstLine = lines.first ?? ""
            var need = 0
            for l in lines.dropFirst() where l.lowercased().hasPrefix("content-length:") {
                need = Int(l.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
            }
            let have = buf.distance(from: sep.upperBound, to: buf.endIndex)
            if have < need, !isComplete, error == nil, buf.count < 8_000_000 {
                self.receiveRequest(conn, buffer: buf)
                return
            }
            let body = buf.subdata(in: sep.upperBound..<buf.endIndex)
            self.route(conn, firstLine: firstLine, head: headText, body: body)
        }
    }

    private func route(_ conn: NWConnection, firstLine: String, head: String, body: Data) {
        if firstLine.hasPrefix("GET /udid.mobileconfig") || firstLine.hasPrefix("GET /getudid.mobileconfig") {
            let h = "HTTP/1.1 200 OK\r\n"
                + "Content-Type: application/x-apple-aspen-config\r\n"
                + "Content-Disposition: attachment; filename=\"yxq-udid.mobileconfig\"\r\n"
                + "Cache-Control: no-store\r\n"
                + "Content-Length: \(config.count)\r\nConnection: close\r\n\r\n"
            var out = Data(h.utf8)
            out.append(config)
            conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
            return
        }
        if firstLine.hasPrefix("POST") {
            handleUdidPost(conn, head: head, body: body)
            return
        }
        if firstLine.hasPrefix("GET ") {
            sendHTML(conn, html: Self.landingHTML(installed: false, profileURL: profileURL))
            return
        }
        conn.cancel()
    }

    /// 解析回传并 301 拉回 App。plist 是明文 XML，直接夹在 DER 里，按字节找得到。
    private func handleUdidPost(_ conn: NWConnection, head: String, body: Data) {
        var id = "", product = "", version = "", serial = ""
        if let s = body.range(of: Data("<?xml".utf8)),
           let e = body.range(of: Data("</plist>".utf8)),
           s.lowerBound < e.upperBound {
            let plist = body.subdata(in: s.lowerBound..<e.upperBound)
            if let dict = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil) as? [String: Any] {
                id = (dict["UDID"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                product = dict["PRODUCT"] as? String ?? ""
                version = dict["VERSION"] as? String ?? ""
                serial = dict["SERIAL"] as? String ?? ""
            }
        }
        InstallLog.shared.add("获取 UDID：收到系统回传 \(body.count) 字节，解析\(id.isEmpty ? "失败" : "成功")")

        var appURL = "yixiangqian://udid"
        if !id.isEmpty {
            let info = [product, version, serial].filter { !$0.isEmpty }.joined(separator: " · ")
            DispatchQueue.main.async {
                self.save(id, info: info, product: product, serial: serial)
                UIPasteboard.general.string = id
                self.endKeepAlive()
            }
            var comps = URLComponents()
            comps.scheme = "yixiangqian"
            comps.host = "udid"
            comps.queryItems = [
                URLQueryItem(name: "udid", value: id),
                URLQueryItem(name: "product", value: product),
                URLQueryItem(name: "version", value: version),
                URLQueryItem(name: "serial", value: serial),
            ]
            appURL = comps.string ?? "yixiangqian://udid?udid=\(id)"
        } else {
            appURL = "yixiangqian://udid?failed=1"
        }
        // Profile Service 必须以 301 应答，Location 指向 App 的 URL Scheme：
        // 设置里显示安装成功，并按 Location 直接把艺祥签拉起来。
        // 解析失败也要回 301，否则设置一律判「无效的描述文件」。
        let resp = "HTTP/1.1 301 Moved Permanently\r\nLocation: \(appURL)\r\nContent-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }

    private func sendHTML(_ conn: NWConnection, html: String) {
        var reply = Data()
        reply.append(Data("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n".utf8))
        reply.append(Data(html.utf8))
        conn.send(content: reply, completion: .contentProcessed { _ in conn.cancel() })
    }

    /// Safari 落地页：安装描述文件 + 装完自动跳回 App
    static func landingHTML(installed: Bool, profileURL: String, udid: String = "", appURL: String = "yixiangqian://") -> String {
        let title = installed ? "已获取 UDID，正在返回艺祥签" : "获取本机 UDID"
        let tip = installed
            ? "描述文件已装好，UDID 已交回 App。如果没自动跳回去，点下面绿色按钮。"
            : "本页会自动开始下载描述文件。系统弹出「此网站正尝试下载一个配置描述文件」时点<b>允许</b>，<br>然后点左上角 ✕ 关掉本页，去「设置 → 已下载描述文件 / 通用 → VPN与设备管理」点安装（要输一次锁屏密码），<br>装完会自动跳回艺祥签。"
        let autoDownload = installed ? "" : """
        <script>
        (function () {
          var p = \(jsString(profileURL));
          setTimeout(function () { try { window.location.href = p; } catch (e) {} }, 350);
        })();
        </script>
        """
        let udidBox = udid.isEmpty ? "" : "<div class=\"mono\">\(udid)</div>"
        let autoJs = (installed && !udid.isEmpty) ? """
        <script>
        (function () {
          var target = \(jsString(appURL));
          function go() { try { window.location.href = target; } catch (e) {} }
          go();
          setTimeout(go, 250);
          setTimeout(go, 900);
          setTimeout(go, 1800);
        })();
        </script>
        """ : ""
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <title>\(title)</title>
        <style>
        :root{color-scheme:light dark}
        body{margin:0;padding:44px 22px;font-family:-apple-system,"PingFang SC",sans-serif;
             background:#f5f6f7;color:#111}
        @media (prefers-color-scheme:dark){body{background:#0f1113;color:#f2f3f5}}
        .card{max-width:420px;margin:0 auto;background:#fff;border-radius:20px;padding:22px;
              box-shadow:0 10px 30px rgba(0,0,0,.08)}
        @media (prefers-color-scheme:dark){.card{background:#191c1f;box-shadow:none}}
        h1{font-size:19px;margin:0 0 10px}
        p{font-size:14px;line-height:1.7;color:#666;margin:0 0 16px}
        @media (prefers-color-scheme:dark){p{color:#9aa0a6}}
        .mono{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12.5px;
              color:#111;background:#f1f3f5;border-radius:10px;padding:10px 12px;
              word-break:break-all;margin:0 0 16px}
        @media (prefers-color-scheme:dark){.mono{background:#0d0f11;color:#e6e8eb}}
        a.btn{display:block;text-align:center;text-decoration:none;border-radius:14px;
              padding:15px;font-size:16px;font-weight:600;margin:12px 0;color:#fff;background:#22c55e}
        a.ghost{background:transparent;color:#22c55e;border:1.5px solid #22c55e}
        .foot{font-size:12px;color:#999;text-align:center;margin-top:16px;line-height:1.7}
        </style></head><body><div class="card">
        <h1>\(title)</h1>
        <p>\(tip)</p>
        \(udidBox)
        <a class="btn" href="\(profileURL)">重新下载描述文件</a>
        <a class="btn ghost" href="\(appURL)">回到艺祥签</a>
        <div class="foot">描述文件只用来读取本机 UDID，安装完可在「设置 → 通用 → VPN与设备管理」里随时删除。</div>
        </div>\(autoDownload)\(autoJs)</body></html>
        """
    }

    private static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s], options: [])) ?? Data()
        let text = String(data: data, encoding: .utf8) ?? "[\"yixiangqian://\"]"
        return String(text.dropFirst().dropLast())
    }
}

// MARK: - 导入证书弹窗

struct BlacklistResult: Equatable {
    let status: String      // none / channel / global
    let count: Int
    let reason: String
    var blocked: Bool { status == "channel" || status == "global" }
}

/// 设备黑名单校验：POST /api/sign/blacklist-lookup {udid}
final class BlacklistChecker {
    static let shared = BlacklistChecker()
    private init() {}

    func check(udid: String) async -> BlacklistResult? {
        let trimmed = udid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8,
              let url = URL(string: AppEnv.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/sign/blacklist-lookup") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["udid": trimmed])
        guard let result = try? await URLSession.shared.data(for: req) else { return nil }
        let (data, resp) = result
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let raw = try? JSONSerialization.jsonObject(with: data),
              let obj = raw as? [String: Any],
              let status = obj["status"] as? String else { return nil }
        return BlacklistResult(
            status: status,
            count: obj["channel_count"] as? Int ?? 0,
            reason: obj["reason"] as? String ?? "")
    }
}

extension Notification.Name {
    static let yxqUdidUpdated = Notification.Name("yxq.udid.updated")
}

struct ImportCertSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var state: AppState

    @State private var p12: URL?
    @State private var prov: URL?
    @State private var p12Label = "未选择"
    @State private var provLabel = "未选择"
    @State private var password = ""
    @State private var busy = false
    @State private var scanning = false
    @State private var pairNote = ""
    @State private var askPassword = false

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("签名全程在本机完成：p12 私钥和描述文件只存在这台设备的沙盒里，不经过服务器。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)

                    SectionCard(title: "一键导入") {
                        VStack(spacing: 12) {
                            Button { pickAny() } label: {
                                fileRow(title: scanning ? "正在识别…" : "选择文件（可多选 / ZIP / 文件夹）",
                                        value: scanning ? "" : "自动配对",
                                        icon: "shippingbox.fill")
                            }
                            .buttonStyle(.plain)
                            .disabled(scanning)
                            if !pairNote.isEmpty {
                                Text(pairNote)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Brand.textMuted)
                                    .lineSpacing(3)
                            }
                            Text("选一个装着 p12 和描述文件的 ZIP 或文件夹，或者直接把两个文件一起选中，App 自己找出来配好；配好之后再单独输证书密码。")
                                .font(.system(size: 11))
                                .foregroundColor(Brand.textMuted)
                                .lineSpacing(3)
                        }
                    }

                    SectionCard(title: "证书文件") {
                        VStack(spacing: 12) {
                            Button { pick(isProfile: false) } label: {
                                fileRow(title: "p12 证书", value: p12Label, icon: "key.fill")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Brand.stroke)
                            Button { pick(isProfile: true) } label: {
                                fileRow(title: "描述文件", value: provLabel, icon: "doc.badge.gearshape")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Brand.stroke)
                            HStack {
                                Text("p12 密码").font(.system(size: 13)).foregroundColor(Brand.textSecond)
                                Spacer()
                                SecureField("证书密码", text: $password)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(Brand.textPrimary)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                        }
                    }

                    PrimaryButton(title: busy ? "导入中…" : "导入到本机",
                                  systemImage: "square.and.arrow.down.fill",
                                  enabled: p12 != nil && !busy,
                                  loading: busy) {
                        doImport()
                    }

                    Text("提示：企业证书不带设备白名单可直接装；个人/免费证书需要把本机 UDID 加进描述文件，否则安装会失败。")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("导入证书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }

        }
        .yxqDetents(medium: true, large: true)
        .sheet(isPresented: $askPassword) { passwordStep }
    }

    /// 第二步：文件配好之后才问密码（芒果签就是这个顺序）
    private var passwordStep: some View {
        AppNavigation {
            VStack(alignment: .leading, spacing: 16) {
                Text("已识别到证书：\(p12Label)")
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textPrimary)
                if !provLabel.isEmpty && provLabel != "未选择" {
                    Text("描述文件：\(provLabel)")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)
                }
                SectionCard(title: "证书密码") {
                    SecureField("导出 p12 时设置的密码", text: $password)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundColor(Brand.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                PrimaryButton(title: busy ? "导入中…" : "确认导入",
                              systemImage: "checkmark.seal.fill",
                              enabled: !password.isEmpty && !busy,
                              loading: busy) {
                    doImport()
                }
                Text("密码只在本机用来解开 p12，不会上传。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                Spacer()
            }
            .padding(18)
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("输入证书密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { askPassword = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    /// 一次选多个文件 / 一个 ZIP / 一个文件夹，自动找出 p12 与描述文件
    private func pickAny() {
        FilePickerCoordinator.presentMultiple([.item]) { urls in
            guard !urls.isEmpty else { return }
            scanning = true
            pairNote = ""
            Task {
                let result = Self.collectCertFiles(urls)
                scanning = false
                if let p = result.0 { p12 = p; p12Label = result.2 }
                if let v = result.1 { prov = v; provLabel = result.3 }
                if result.0 == nil {
                    pairNote = "没找到 .p12 证书文件。ZIP 里请确认包含 p12（也可能是 .pfx）。"
                    state.showToast(.init(text: "没找到 p12 证书文件", isError: true))
                    return
                }
                pairNote = result.1 == nil
                    ? "已找到证书，但没找到描述文件（.mobileprovision）。企业证书可以先只导入证书。"
                    : "已自动配好证书和描述文件，下一步输入密码。"
                password = ""
                askPassword = true
            }
        }
    }

    /// 在选中的文件 / 文件夹 / ZIP 里递归找 p12 与 mobileprovision，返回落到沙盒的路径
    private static func collectCertFiles(_ urls: [URL]) -> (URL?, URL?, String, String) {
        let fm = FileManager.default
        var foundP12: URL?
        var foundProv: URL?
        var p12Name = ""
        var provName = ""

        func consider(_ u: URL) {
            let ext = u.pathExtension.lowercased()
            if ext == "p12" || ext == "pfx" {
                if foundP12 == nil, let s = try? FileInbox.stage(u) {
                    foundP12 = s; p12Name = u.lastPathComponent
                }
            } else if ext == "mobileprovision" || ext == "provisionprofile" {
                if foundProv == nil, let s = try? FileInbox.stage(u) {
                    foundProv = s; provName = u.lastPathComponent
                }
            }
        }

        func walk(_ dir: URL, depth: Int) {
            guard depth < 6 else { return }
            let all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for u in all {
                let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { walk(u, depth: depth + 1) } else { consider(u) }
            }
        }

        for raw in urls {
            let scoped = raw.startAccessingSecurityScopedResource()
            defer { if scoped { raw.stopAccessingSecurityScopedResource() } }
            let isDir = (try? raw.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                walk(raw, depth: 0)
            } else if raw.pathExtension.lowercased() == "zip" {
                let out = fm.temporaryDirectory.appendingPathComponent("yxq-certzip-\(UUID().uuidString)", isDirectory: true)
                try? fm.createDirectory(at: out, withIntermediateDirectories: true)
                if yxq_unzip(raw.path, out.path) == 0 { walk(out, depth: 0) }
                try? fm.removeItem(at: out)
            } else {
                consider(raw)
            }
        }
        return (foundP12, foundProv, p12Name, provName)
    }

    private func fileRow(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Brand.cyan).frame(width: 22)
            Text(title).font(.system(size: 13)).foregroundColor(Brand.textPrimary)
            Spacer()
            Text(value).font(.system(size: 11.5)).foregroundColor(Brand.textMuted).lineLimit(1)
            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundColor(Brand.textMuted)
        }
        .contentShape(Rectangle())
    }

    /// 打开系统「文件」，选完先落沙盒
    private func pick(isProfile: Bool) {
        FilePickerCoordinator.present([.item]) { url in
            guard let url else { return }
            do {
                let staged = try FileInbox.stage(url)
                if isProfile {
                    prov = staged
                    provLabel = url.lastPathComponent
                } else {
                    p12 = staged
                    p12Label = url.lastPathComponent
                }
            } catch {
                state.showToast(.init(text: "读取文件失败：\(error.localizedDescription)", isError: true))
            }
        }
    }

    private func doImport() {
        guard let p12 else { return }
        let p12Ext = p12.pathExtension.lowercased()
        guard p12Ext == "p12" || p12Ext == "pfx" else {
            state.showToast(.init(text: "证书请选择 .p12 文件", isError: true))
            return
        }
        if password.isEmpty {
            // 文件先选好，密码单独一步问，不再一上来就拦着要密码
            askPassword = true
            return
        }
        busy = true
        Task {
            do {
                let cert = try LocalCertStore.shared.importCert(p12: p12, prov: prov, password: password)
                state.showToast(.init(text: "已导入：\(cert.name)", isError: false))
                askPassword = false
                dismiss()
            } catch {
                state.showToast(.init(text: error.localizedDescription, isError: true))
            }
            busy = false
        }
    }
}





// MARK: - 插件解包（zip / deb）与注入预检

/// 注入前按「文件真实内容」落地：不看扩展名，看魔数。
/// 芒果签的做法也是先解包再注入，压缩包不会被当成 dylib 硬塞进去。
enum PluginMaterialize {
    enum Kind: Equatable { case macho, framework, zip, deb, gzip, empty, unknown(String) }

    static func kind(of url: URL) -> Kind {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return .unknown("文件不存在") }
        if isDir.boolValue {
            return url.pathExtension.lowercased() == "framework" ? .framework : .unknown("这是个文件夹，不是插件")
        }
        guard let h = try? FileHandle(forReadingFrom: url) else { return .unknown("文件读不出来") }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 8)) ?? Data()
        if head.isEmpty { return .empty }
        let b = [UInt8](head)
        if b.count >= 4 {
            let le = UInt32(b[0]) | (UInt32(b[1]) << 8) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 24)
            let be = (UInt32(b[0]) << 24) | (UInt32(b[1]) << 16) | (UInt32(b[2]) << 8) | UInt32(b[3])
            if le == 0xfeedface || le == 0xfeedfacf || be == 0xfeedface || be == 0xfeedfacf
                || be == 0xcafebabe || be == 0xcafebabf { return .macho }
            if b[0] == 0x50 && b[1] == 0x4B && (b[2] == 3 || b[2] == 5 || b[2] == 7) { return .zip }
            if b[0] == 0x1f && b[1] == 0x8b { return .gzip }
        }
        if head.starts(with: Data("!<arch>\n".utf8)) { return .deb }
        // 外链下载失败时经常存下来一张网页 / 一段 JSON，别让用户以为是插件坏了
        let text = String(decoding: head, as: UTF8.self).lowercased()
        if text.hasPrefix("<!do") || text.hasPrefix("<htm") || text.hasPrefix("<?xm") {
            return .unknown("下下来的是一张网页，不是插件（外链失效或需要登录），请重新下载或换本地文件导入")
        }
        if text.hasPrefix("{") || text.hasPrefix("[") {
            return .unknown("下下来的是一段接口返回，不是插件（外链失效或需要登录），请重新下载")
        }
        // 有些站点把 deb 改了扩展名，或者外层是 ar 但内容被截断
        let ext = url.pathExtension.lowercased()
        if ext == "deb" { return .deb }
        if ext == "zip" { return .zip }
        let magic = b.prefix(4).map { String(format: "%02X", $0) }.joined(separator: " ")
        return .unknown("既不是 Mach-O，也不是 zip / deb 压缩包（文件头 \(magic)）")
    }

    /// 返回真正可以注入的文件列表
    static func resolve(_ url: URL) throws -> [URL] {
        let k = kind(of: url)
        switch k {
        case .macho, .framework:
            return [url]
        case .zip, .deb:
            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("yxq-inject", isDirectory: true)
            try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            // 按扩展名分流：内容认出是 deb 但后缀是别的，先改名再解
            var src = url
            let wantExt = (k == .deb) ? "deb" : "zip"
            if url.pathExtension.lowercased() != wantExt {
                let renamed = work.appendingPathComponent(UUID().uuidString + "." + wantExt)
                try? FileManager.default.removeItem(at: renamed)
                try? FileManager.default.copyItem(at: url, to: renamed)
                if FileManager.default.fileExists(atPath: renamed.path) { src = renamed }
            }
            let found = try PluginUnpack.unpack(src, into: work)
            guard !found.isEmpty else {
                throw LocalSignError.signFailed("\(url.lastPathComponent) 解开后没有 dylib / framework")
            }
            InstallLog.shared.add("已解包 \(url.lastPathComponent) → \(found.map { $0.lastPathComponent }.joined(separator: "、"))")
            return found
        case .gzip:
            throw LocalSignError.signFailed("\(url.lastPathComponent) 是 gzip 压缩文件，请先解压成 .dylib 或 .deb 再注入")
        case .empty:
            throw LocalSignError.signFailed("\(url.lastPathComponent) 是空文件（下载可能没完成），请重新下载")
        case .unknown(let why):
            throw LocalSignError.signFailed("\(url.lastPathComponent) 不能注入：\(why)")
        }
    }
}

/// 把 .zip / .deb 解开，挑出可以注入的 .dylib 和 .framework
enum PluginUnpack {
    static func unpack(_ src: URL, into root: URL) throws -> [URL] {
        let ext = src.pathExtension.lowercased()
        let work = root.appendingPathComponent("unpack-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        switch ext {
        case "zip":
            guard yxq_unzip(src.path, work.path) == 0 else {
                throw LocalSignError.signFailed("zip 解压失败，文件可能损坏")
            }
        case "deb":
            do {
                try unpackDeb(src, into: work)
            } catch {
                // 本机只认 gz/未压缩；xz、zst 这些交给服务器解，临时文件响应后即删
                let remoteZip = try PluginRemote.unpack(src)
                let remoteDir = work.appendingPathComponent("remote", isDirectory: true)
                try FileManager.default.createDirectory(at: remoteDir, withIntermediateDirectories: true)
                guard yxq_unzip(remoteZip.path, remoteDir.path) == 0 else {
                    throw LocalSignError.signFailed("服务器解包结果打不开")
                }
                let remoteFound = collect(remoteDir)
                if !remoteFound.isEmpty { return remoteFound }
                throw error
            }
        default:
            throw LocalSignError.signFailed("只支持 .dylib / .framework / .zip / .deb")
        }

        let found = collect(work)
        guard !found.isEmpty else {
            throw LocalSignError.signFailed("包里没有找到 .dylib 或 .framework")
        }
        return found
    }

    /// 递归收集 dylib / framework（framework 整包收，不再往里钻）
    private static func collect(_ root: URL) -> [URL] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        var seen = Set<String>()
        for case let u as URL in walker {
            let name = u.lastPathComponent
            let low = name.lowercased()
            if u.pathExtension.lowercased() == "framework" {
                if seen.insert(name).inserted { out.append(u) }
                walker.skipDescendants()
                continue
            }
            if u.pathExtension.lowercased() == "dylib", seen.insert(name).inserted {
                out.append(u)
                continue
            }
            _ = low
        }
        return out
    }

    /// deb = ar 归档：找出 data.tar(.gz)，解出 tar，再走 tar 解包
    private static func unpackDeb(_ src: URL, into work: URL) throws {
        let data = try Data(contentsOf: src, options: .mappedIfSafe)
        guard data.count > 68, data.prefix(8) == Data("!<arch>\n".utf8) else {
            throw LocalSignError.signFailed("不是有效的 deb（ar 头不对）")
        }
        var offset = 8
        var memberName = ""
        var memberRange: Range<Int>?
        while offset + 60 <= data.count {
            let header = data.subdata(in: offset..<(offset + 60))
            let name = String(decoding: header.subdata(in: 0..<16).prefix { $0 != 0 && $0 != 0x20 }, as: UTF8.self)
            guard let size = Int(String(decoding: header.subdata(in: 48..<58), as: UTF8.self).trimmingCharacters(in: .whitespaces)) else { break }
            let body = offset + 60
            guard body + size <= data.count else { break }
            if name.hasPrefix("data.tar") {
                memberName = name
                memberRange = body..<(body + size)
                break
            }
            offset = body + size + (size % 2)
        }
        guard let range = memberRange else {
            throw LocalSignError.signFailed("deb 里没有 data.tar（可能不是软件包）")
        }
        let blob = data.subdata(in: range)
        let tarURL = work.appendingPathComponent("data.tar")

        if memberName.hasSuffix(".gz") {
            let gz = work.appendingPathComponent("data.tar.gz")
            try blob.write(to: gz)
            guard let plain = Gzip.inflate(blob) else {
                throw LocalSignError.signFailed("deb 的 data.tar.gz 解压失败")
            }
            try plain.write(to: tarURL)
        } else if memberName.hasSuffix(".tar") {
            try blob.write(to: tarURL)
        } else {
            let kind = memberName.replacingOccurrences(of: "data.tar.", with: "")
            throw LocalSignError.signFailed("这个 deb 用 \(kind) 压缩，本机解不了：请改用 zip 版，或让作者提供 gz 版本")
        }

        try untar(tarURL, into: work.appendingPathComponent("payload", isDirectory: true))
        try? FileManager.default.removeItem(at: tarURL)
    }

    /// 极简 tar 解包：只处理普通文件和目录，支持 GNU 长文件名（L）
    private static func untar(_ tar: URL, into root: URL) throws {
        let data = try Data(contentsOf: tar, options: .mappedIfSafe)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var offset = 0
        var pendingLongName: String?

        func field(_ head: Data, _ start: Int, _ len: Int) -> String {
            let sub = head.subdata(in: start..<(start + len))
            return String(decoding: sub.prefix { $0 != 0 }, as: UTF8.self)
        }

        while offset + 512 <= data.count {
            let head = data.subdata(in: offset..<(offset + 512))
            if head.allSatisfy({ $0 == 0 }) { break }
            var name = field(head, 0, 100)
            if let long = pendingLongName { name = long; pendingLongName = nil }
            let prefix = field(head, 345, 155)
            if !prefix.isEmpty { name = prefix + "/" + name }
            guard let size = Int(field(head, 124, 12).trimmingCharacters(in: .whitespaces), radix: 8) else { break }
            let type = head[head.startIndex + 156]
            let bodyStart = offset + 512
            guard bodyStart + size <= data.count else { break }
            let body = data.subdata(in: bodyStart..<(bodyStart + size))

            let clean = name.hasPrefix("/") ? String(name.dropFirst()) : name
            if !clean.isEmpty, !clean.contains("..") {
                let dest = root.appendingPathComponent(clean)
                switch type {
                case 0x4C: // 'L' GNU 长文件名
                    pendingLongName = String(decoding: body.prefix { $0 != 0 }, as: UTF8.self)
                case 0x35: // '5' 目录
                    try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
                case 0x30, 0x00: // '0' / 普通文件
                    try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? body.write(to: dest)
                default:
                    break
                }
            }
            offset = bodyStart + ((size + 511) / 512) * 512
        }
    }
}

/// 注入前预检：架构、重复注入、依赖缺失
enum InjectPrecheck {
    struct Issue {
        let text: String
        let fatal: Bool
    }

    static func run(exe: URL, plugins: [String], destIsFrameworks: Bool) -> [Issue] {
        var issues: [Issue] = []
        let exeArchs = archs(of: exe)
        let exeDeps = MachOInspector.inspect(exe).dependencies
        var names = Set<String>()
        var available = Set<String>()

        for path in plugins {
            let url = URL(fileURLWithPath: path)
            let binary = MachOInspector.pluginBinary(url)
            let info = MachOInspector.inspect(binary)
            let name = url.lastPathComponent
            if info.isReadable { available.insert(name.lowercased()) } else {
                issues.append(.init(text: "\(name) 不是有效的 Mach-O，注入后会启动失败", fatal: true))
                continue
            }
            if !exeArchs.isEmpty, !info.architectures.isEmpty {
                let missing = info.architectures.filter { !exeArchs.contains($0) }
                if missing.count == info.architectures.count {
                    issues.append(.init(text: "\(name) 架构（\(info.architectures.joined(separator: "/"))）和目标 App（\(exeArchs.joined(separator: "/"))）不一致", fatal: true))
                }
            }
            if !names.insert(name.lowercased()).inserted {
                issues.append(.init(text: "\(name) 选了两次，只会注入一次", fatal: false))
            }
            let installed = info.installName.isEmpty ? name : (info.installName as NSString).lastPathComponent
            if exeDeps.contains(where: { ($0 as NSString).lastPathComponent == installed }) {
                issues.append(.init(text: "目标 App 里已经有 \(installed)，会重复加载", fatal: true))
            }
        }

        for path in plugins {
            let url = URL(fileURLWithPath: path)
            let info = MachOInspector.inspect(MachOInspector.pluginBinary(url))
            for dep in info.dependencies {
                let low = dep.lowercased()
                let isRelative = low.hasPrefix("@rpath/") || low.hasPrefix("@loader_path/") || low.hasPrefix("@executable_path/")
                guard isRelative else { continue }
                let base = (dep as NSString).lastPathComponent
                if available.contains(base.lowercased()) { continue }
                if low.contains("libswift") || low.contains("substrate") || low.contains("ellekit") || low.contains("hooker") { continue }
                issues.append(.init(text: "\(url.lastPathComponent) 依赖 \(base)，包里没找到，可能需要先加注入运行库", fatal: false))
            }
            _ = destIsFrameworks
        }
        return issues
    }

    /// 读 fat / thin 头，列出架构名
    static func archs(of url: URL) -> [String] {
        guard let h = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? h.close() }
        guard let head = try? h.read(upToCount: 4096), head.count >= 8 else { return [] }
        func be32(_ o: Int) -> UInt32 {
            guard o + 4 <= head.count else { return 0 }
            let b = [UInt8](head)
            return (UInt32(b[o]) << 24) | (UInt32(b[o + 1]) << 16) | (UInt32(b[o + 2]) << 8) | UInt32(b[o + 3])
        }
        func le32(_ o: Int) -> UInt32 {
            guard o + 4 <= head.count else { return 0 }
            let b = [UInt8](head)
            return UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
        }
        func name(_ cpu: UInt32) -> String {
            switch cpu {
            case 0x0100000c: return "arm64"
            case 0x01000007: return "x86_64"
            case 12: return "arm"
            default: return "cpu-\(cpu)"
            }
        }
        let magic = le32(0)
        if be32(0) == 0xcafebabe || be32(0) == 0xcafebabf {
            let is64 = be32(0) == 0xcafebabf
            let count = Int(be32(4))
            let entry = is64 ? 32 : 20
            var out: [String] = []
            for i in 0..<max(0, min(count, 16)) {
                out.append(name(be32(8 + i * entry)))
            }
            return out
        }
        if magic == 0xfeedfacf || magic == 0xfeedface {
            return [name(le32(4))]
        }
        return []
    }
}


// MARK: - 服务端解包 / 运行库下载

enum PluginRemote {
    /// 把 deb / zip 丢给服务器解包，拿回只含 dylib/framework 的 zip
    static func unpack(_ src: URL) throws -> URL {
        let boundary = "----YXQUnpack\(UUID().uuidString)"
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        add("--\(boundary)\r\n")
        add("Content-Disposition: form-data; name=\"file\"; filename=\"\(src.lastPathComponent)\"\r\n")
        add("Content-Type: application/octet-stream\r\n\r\n")
        body.append(try Data(contentsOf: src))
        add("\r\n--\(boundary)--\r\n")

        guard let url = URL(string: "/api/v1/plugins/unpack", relativeTo: AppEnv.apiBaseURL) else {
            throw LocalSignError.signFailed("服务器地址异常")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let sem = DispatchSemaphore(value: 0)
        var payload: Data?
        var failure: String?
        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            if let err {
                failure = "上传失败：\(err.localizedDescription)"
                return
            }
            guard let data, let http = resp as? HTTPURLResponse else {
                failure = "服务器没有响应"
                return
            }
            guard http.statusCode == 200, data.starts(with: Data("PK".utf8)) else {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let msg = obj["msg"] as? String {
                    failure = msg
                } else {
                    failure = "服务器解包失败（\(http.statusCode)）"
                }
                return
            }
            payload = data
        }.resume()
        sem.wait()

        if let failure { throw LocalSignError.signFailed(failure) }
        guard let payload else { throw LocalSignError.signFailed("服务器没有返回文件") }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("remote-\(UUID().uuidString).zip")
        try payload.write(to: out)
        return out
    }

    /// 下载内置注入运行库（ElleKit）
    static func runtime(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("yxq-runtime", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = name == "injector" ? "libinjector.dylib" : "libellekit.dylib"
        let dst = dir.appendingPathComponent(file)
        if let size = (try? FileManager.default.attributesOfItem(atPath: dst.path))?[.size] as? Int, size > 10_000 {
            return dst
        }
        guard var comps = URLComponents(url: AppEnv.apiBaseURL.appendingPathComponent("/api/v1/plugins/runtime"), resolvingAgainstBaseURL: false) else {
            throw LocalSignError.signFailed("服务器地址异常")
        }
        comps.queryItems = [URLQueryItem(name: "name", value: name)]
        guard let url = comps.url else { throw LocalSignError.signFailed("服务器地址异常") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 120

        let sem = DispatchSemaphore(value: 0)
        var payload: Data?
        var failure: String?
        URLSession.shared.dataTask(with: req) { data, resp, err in
            defer { sem.signal() }
            if let err {
                failure = "下载失败：\(err.localizedDescription)"
                return
            }
            guard let data, let http = resp as? HTTPURLResponse, http.statusCode == 200, data.count > 10_000 else {
                failure = "运行库下载失败"
                return
            }
            payload = data
        }.resume()
        sem.wait()

        if let failure { throw LocalSignError.signFailed(failure) }
        guard let payload else { throw LocalSignError.signFailed("运行库下载失败") }
        try payload.write(to: dst)
        return dst
    }
}

/// gzip 解压（deb 里的 data.tar.gz），用系统 Compression 解码 deflate 段
enum Gzip {
    static func inflate(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var p = 10
        if flags & 0x04 != 0 {
            guard p + 2 <= bytes.count else { return nil }
            p += 2 + (Int(bytes[p]) | (Int(bytes[p + 1]) << 8))
        }
        if flags & 0x08 != 0 { while p < bytes.count, bytes[p] != 0 { p += 1 }; p += 1 }
        if flags & 0x10 != 0 { while p < bytes.count, bytes[p] != 0 { p += 1 }; p += 1 }
        if flags & 0x02 != 0 { p += 2 }
        guard p < bytes.count - 8 else { return nil }
        let isize = Int(UInt32(bytes[bytes.count - 4])
                        | (UInt32(bytes[bytes.count - 3]) << 8)
                        | (UInt32(bytes[bytes.count - 2]) << 16)
                        | (UInt32(bytes[bytes.count - 1]) << 24))
        guard isize > 0 else { return nil }
        let body = Data(bytes[p..<(bytes.count - 8)])
        var dst = [UInt8](repeating: 0, count: isize)
        var written = 0
        dst.withUnsafeMutableBufferPointer { out in
            body.withUnsafeBytes { src in
                guard let o = out.baseAddress, let s = src.bindMemory(to: UInt8.self).baseAddress else { return }
                written = compression_decode_buffer(o, isize, s, body.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(dst[0..<written])
    }
}

// MARK: - 本机 HTTPS 安装服务（真证书 + 回环，点一下直接弹系统安装）

/// 本机安装用的 TLS 证书：lh.yixsc.cn 的 Let's Encrypt 证书（公网真证书，系统自带信任）。
/// 只要 lh.yixsc.cn 解析到 127.0.0.1，系统安装器就会把请求打到 App 自己身上。
enum LHInstallCert {
    static let host = "lh.yixsc.cn"
    static let p12Password = "yxq-le-2026"

    private static let p12Lines: [String] = [
        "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"
    ]

    private static var cache: (SecIdentity, [SecCertificate])?

    static func credentials() -> (SecIdentity, [SecCertificate])? {
        if let c = cache { return c }
        let text = p12Lines.joined()
        guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else {
            InstallLog.shared.add("TLS 证书 base64 解不开")
            return nil
        }
        var items: CFArray?
        let opts: [String: Any] = [kSecImportExportPassphrase as String: p12Password]
        let status = SecPKCS12Import(data as CFData, opts as CFDictionary, &items)
        guard status == errSecSuccess,
              let list = items as? [[String: Any]],
              let first = list.first,
              let rawIdentity = first[kSecImportItemIdentity as String] else {
            InstallLog.shared.add("TLS 证书导入失败 \(status)")
            return nil
        }
        let identity = rawIdentity as! SecIdentity
        var chain: [SecCertificate] = []
        if let arr = first[kSecImportItemCertChain as String] as? [SecCertificate] {
            chain = arr
        }
        if chain.isEmpty, let leaf = first[kSecImportItemCertChain as String] as? NSArray {
            for obj in leaf {
                let cf = obj as CFTypeRef
                if CFGetTypeID(cf) == SecCertificateGetTypeID() {
                    chain.append((obj as! SecCertificate))
                }
            }
        }
        cache = (identity, chain)
        return cache
    }
}

/// 本机 HTTPS 安装服务：NWListener + TLS（证书是 lh.yixsc.cn 的真证书），
/// manifest 与 ipa 都从 https://lh.yixsc.cn:端口 取，监听只在本机回环。
final class TLSInstallServer {
    var ipaURL: (() -> URL?)?
    var bundleId: String = ""
    var version: String = "1.0"
    var title: String = "应用"
    var onLog: ((String) -> Void)?

    private(set) var port: UInt16 = 0
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "yxq.install.tls", qos: .userInitiated)
    private var requests = 0

    func start(from: UInt16, to: UInt16) -> UInt16? {
        guard let (identity, chain) = LHInstallCert.credentials() else { return nil }
        var secId = sec_identity_create_with_certificates(identity, chain as CFArray)
        if secId == nil { secId = sec_identity_create(identity) }
        guard let secId else { return nil }

        for p in from...to {
            if let l = makeListener(port: p, secId: secId, loopbackOnly: true) {
                port = p
                listener = l
                onLog?("HTTPS 服务就绪 https://\(LHInstallCert.host):\(p)（仅回环）")
                return p
            }
            if let l = makeListener(port: p, secId: secId, loopbackOnly: false) {
                port = p
                listener = l
                onLog?("HTTPS 服务就绪 https://\(LHInstallCert.host):\(p)（全网卡）")
                return p
            }
        }
        onLog?("HTTPS 服务起不来：\(from)-\(to) 全失败")
        return nil
    }

    private func makeListener(port p: UInt16, secId: sec_identity_t, loopbackOnly: Bool) -> NWListener? {
        guard let nwPort = NWEndpoint.Port(rawValue: p) else { return nil }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secId)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        params.allowLocalEndpointReuse = true
        if loopbackOnly {
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        }
        let created: NWListener?
        if loopbackOnly {
            created = try? NWListener(using: params)
        } else {
            created = try? NWListener(using: params, on: nwPort)
        }
        guard let l = created else { return nil }

        let sem = DispatchSemaphore(value: 0)
        var ready = false
        l.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready = true
                sem.signal()
            case .failed, .cancelled:
                sem.signal()
            default:
                break
            }
        }
        l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        l.start(queue: queue)
        _ = sem.wait(timeout: .now() + 2.5)
        if ready { return l }
        l.cancel()
        return nil
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    // MARK: - HTTP over TLS

    private func accept(_ conn: NWConnection) {
        conn.stateUpdateHandler = { state in
            if case .failed = state { conn.cancel() }
        }
        conn.start(queue: queue)
        readRequest(conn, buffer: Data())
    }

    private func readRequest(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let chunk, !chunk.isEmpty { buf.append(chunk) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[buf.startIndex..<range.lowerBound], as: UTF8.self)
                self.respond(conn, head: head)
                return
            }
            if error != nil || isComplete || buf.count > 65536 {
                conn.cancel()
                return
            }
            self.readRequest(conn, buffer: buf)
        }
    }

    private func respond(_ conn: NWConnection, head: String) {
        requests += 1
        let lines = head.components(separatedBy: "\r\n")
        let first = lines.first ?? ""
        let parts = first.split(separator: " ")
        var path = parts.count > 1 ? String(parts[1]) : "/"
        if let q = path.firstIndex(of: "?") { path = String(path[path.startIndex..<q]) }
        var rangeHeader: String?
        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("range:") {
                rangeHeader = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            }
        }
        onLog?("收到请求 \(first)#\(requests)")

        switch path {
        case "/app.plist", "/manifest.plist":
            let body = manifest()
            send(conn, head: httpHead(code: 200, type: "text/xml; charset=utf-8",
                                      length: body.count, extra: ""), body: body)
        case "/app.ipa":
            sendIPA(conn, range: rangeHeader)
        case "/":
            let body = Data("<html><body>ok</body></html>".utf8)
            send(conn, head: httpHead(code: 200, type: "text/html; charset=utf-8",
                                      length: body.count, extra: ""), body: body)
        default:
            let body = Data("not found".utf8)
            send(conn, head: "HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n",
                 body: body)
        }
    }

    private func httpHead(code: Int, type: String, length: Int, extra: String) -> String {
        let status: String
        switch code {
        case 200: status = "200 OK"
        case 206: status = "206 Partial Content"
        default: status = "\(code) Error"
        }
        return "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\n\(extra)Connection: close\r\n\r\n"
    }

    private func send(_ conn: NWConnection, head: String, body: Data) {
        conn.send(content: Data(head.utf8), completion: .contentProcessed { error in
            if error != nil { conn.cancel(); return }
            conn.send(content: body, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })
        })
    }

    private func sendIPA(_ conn: NWConnection, range: String?) {
        guard let url = ipaURL?() else {
            let body = Data("no ipa".utf8)
            send(conn, head: httpHead(code: 404, type: "text/plain", length: body.count, extra: ""), body: body)
            return
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let total = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        guard total > 0, let fh = try? FileHandle(forReadingFrom: url) else {
            let body = Data("ipa unreadable".utf8)
            send(conn, head: httpHead(code: 404, type: "text/plain", length: body.count, extra: ""), body: body)
            return
        }

        var start = 0
        var end = total - 1
        var code = 200
        var extra = "Accept-Ranges: bytes\r\n"
        if let r = range, r.lowercased().hasPrefix("bytes=") {
            let body = r.dropFirst(6)
            let pieces = body.split(separator: "-", omittingEmptySubsequences: false)
            if let s = Int(pieces.first ?? ""), s >= 0, s < total { start = s }
            if pieces.count > 1, let e = Int(pieces[1]), e >= start, e < total { end = e }
            code = 206
            extra += "Content-Range: bytes \(start)-\(end)/\(total)\r\n"
        }
        let length = end - start + 1
        fh.seek(toFileOffset: UInt64(start))
        InstallLog.shared.add("开始发送 IPA：\(length)/\(total) 字节")
        let head = httpHead(code: code, type: "application/octet-stream", length: length,
                            extra: extra + "Content-Disposition: attachment; filename=\"app.ipa\"\r\n")
        conn.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] error in
            if error != nil { conn.cancel(); return }
            self?.pump(conn, fh: fh, remaining: length)
        })
    }

    private func pump(_ conn: NWConnection, fh: FileHandle, remaining: Int) {
        if remaining <= 0 {
            conn.cancel()
            return
        }
        let n = min(262144, remaining)
        let data = fh.readData(ofLength: n)
        if data.isEmpty {
            conn.cancel()
            return
        }
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            if error != nil { conn.cancel(); return }
            self?.pump(conn, fh: fh, remaining: remaining - data.count)
        })
    }

    private func manifest() -> Data {
        let payload = "https://\(LHInstallCert.host):\(port)/app.ipa"
        let dict: [String: Any] = [
            "items": [[
                "assets": [["kind": "software-package", "url": payload]],
                "metadata": ["bundle-identifier": bundleId,
                             "bundle-version": version,
                             "kind": "software",
                             "title": title]
            ]]
        ]
        return (try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)) ?? Data()
    }
}
