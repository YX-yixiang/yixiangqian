//
//  Models.swift
//  艺祥签
//

import Foundation

struct APIEnvelope<T: Decodable>: Decodable {
    let code: Int
    let msg: String
    let data: T?
}

// MARK: - 配置

struct ServerConfig: Decodable {
    let appName: String?
    let siteUrl: String?
    let apiBase: String?
    let about: String?
    let allowSource: Int?
    let uploadLimitMb: Int?
    let zsignReady: Bool?
    let notice: NoticeItem?
    let version: VersionInfo?
    let support: String?
    let socialQq: String?
    let socialTg: String?
    let socialWechat: String?
    /// 公众号名称与二维码，用于「关注公众号」弹窗的「去关注」
    let wechatMpName: String?
    let wechatMpQr: String?
    let socialReward: String?
    let onlineSignUrl: String?
}

struct NoticeItem: Decodable, Identifiable {
    let id: Int
    let title: String
    let content: String?
    let type: String?
    let createdAt: String?
}

struct VersionInfo: Decodable {
    let version: String
    let build: String?
    let note: String?
    let url: String?
    let force: Int?
}

// MARK: - 用户

struct UserPayload: Decodable {
    let id: Int
    let nickname: String
    let udid: String?
    let device: String?
    let certCount: Int?
    let signedCount: Int?
    let createdAt: String?
    let username: String?
    let qqEmail: String?
    let registered: Bool?
}

struct RegisterResult: Decodable {
    let token: String
    let user: UserPayload
}

struct AccountUpdateResult: Decodable {
    let user: UserPayload
}

/// POST /mail/send-code
struct MailCodeResult: Decodable {
    let ttl: Int?
    let resendAfter: Int?
    enum CodingKeys: String, CodingKey {
        case ttl
        case resendAfter = "resend_after"
    }
}

/// POST /cert/inspect —— 直接问 Apple OCSP 的单本证书体检结果，不经过证书站
struct CertInspectResult: Decodable {
    struct Profile: Decodable {
        let name: String?
        let uuid: String?
        let teamId: String?
        let appId: String?
        let expireAt: String?
        let daysLeft: Int?
        let deviceCount: Int?
        let allDevices: Bool?
        let deviceOk: Bool?
        enum CodingKeys: String, CodingKey {
            case name, uuid
            case teamId = "team_id"
            case appId = "app_id"
            case expireAt = "expire_at"
            case daysLeft = "days_left"
            case deviceCount = "device_count"
            case allDevices = "all_devices"
            case deviceOk = "device_ok"
        }
    }

    let state: String
    let label: String
    let detail: String?
    let revoked: Bool?
    let expired: Bool?
    let tooOld: Bool?
    let ocspStatus: String?
    let subject: String?
    let issuedAt: String?
    let expireAt: String?
    let ageDays: Int?
    let daysLeft: Int?
    let checkedAt: String?
    let profile: Profile?

    enum CodingKeys: String, CodingKey {
        case state, label, detail, revoked, expired, subject, profile
        case tooOld = "too_old"
        case ocspStatus = "ocsp_status"
        case issuedAt = "issued_at"
        case expireAt = "expire_at"
        case ageDays = "age_days"
        case daysLeft = "days_left"
        case checkedAt = "checked_at"
    }

    var isBad: Bool { ["revoked", "expired", "no_device", "too_old"].contains(state) }
}

// MARK: - 云端证书「刷新拉取」

struct PulledCertList: Decodable {
    let total: Int
    let udid: String?
    let list: [PulledCert]

    enum CodingKeys: String, CodingKey { case total, udid, list }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        udid = try? c.decodeIfPresent(String.self, forKey: .udid)
        // 逐本解：某一本字段缺失/类型不对，只丢那一本，不再整批解不开
        let wrapped = (try? c.decodeIfPresent([YXQFailable<PulledCert>].self, forKey: .list)) ?? []
        list = wrapped.compactMap { $0.value }
    }
}

/// 包一层「解不开就当 nil」，避免一条坏数据把整个数组连带整批证书拖垮
struct YXQFailable<Base: Decodable>: Decodable {
    let value: Base?
    init(from decoder: Decoder) throws {
        value = try? Base(from: decoder)
    }
}

struct PulledCert: Decodable, Identifiable {
    let id: String
    let source: String
    /// 后台证书站接口的数字 ID。运行日志只显示这个，不显示渠道名称。
    let sourceId: Int
    let name: String
    let p12: String
    let mobileprovision: String
    let password: String
    let state: String
    let stateLabel: String
    let expireAt: String
    let daysLeft: Int?

    enum CodingKeys: String, CodingKey {
        case id, source, name, p12, mobileprovision, password, state
        case sourceId = "source_id"
        case stateLabel = "state_label"
        case expireAt = "expire_at"
        case daysLeft = "days_left"
    }

    // 服务端多本证书里只要有一本的 expire_at 是 null、id 是数字，整批就解不开，
    // 表现为「服务端返回无法解析」。这里全部按可缺省处理，缺什么补什么。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var rawId = ""
        if let s = try? c.decodeIfPresent(String.self, forKey: .id) { rawId = s }
        else if let n = try? c.decodeIfPresent(Int.self, forKey: .id) { rawId = String(n) }
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? ""
        if let n = try? c.decodeIfPresent(Int.self, forKey: .sourceId) { sourceId = n }
        else if let s = try? c.decodeIfPresent(String.self, forKey: .sourceId), let n = Int(s) { sourceId = n }
        else { sourceId = 0 }
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        p12 = (try? c.decodeIfPresent(String.self, forKey: .p12)) ?? ""
        mobileprovision = (try? c.decodeIfPresent(String.self, forKey: .mobileprovision)) ?? ""
        // 服务端 id 可能是空串，多本同为空会让 SwiftUI 列表认成同一条；用描述文件内容兜一个唯一 id
        id = rawId.isEmpty ? String(mobileprovision.prefix(48)) : rawId
        password = (try? c.decodeIfPresent(String.self, forKey: .password)) ?? ""
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? ""
        stateLabel = (try? c.decodeIfPresent(String.self, forKey: .stateLabel)) ?? ""
        expireAt = (try? c.decodeIfPresent(String.self, forKey: .expireAt)) ?? ""
        daysLeft = try? c.decodeIfPresent(Int.self, forKey: .daysLeft)
    }
}

// MARK: - 证书

struct CertItem: Decodable, Identifiable {
    let id: Int
    let name: String
    let type: String?
    let typeName: String?
    let expireAt: String?
    let status: String?
    let deviceLimit: Int?
    let deviceCount: Int?
    let allDevices: Bool?
    let note: String?

    var isValid: Bool { status == "valid" }
    var statusText: String {
        switch status {
        case "valid": return "有效"
        case "expired": return "已过期"
        case "disabled": return "已停用"
        default: return "未知"
        }
    }
}

// MARK: - 应用

struct AppItem: Decodable, Identifiable {
    let id: Int
    let name: String
    let bundleId: String?
    let version: String?
    let icon: String?
    let size: Int?
    let sizeText: String?
    let category: String?
    let description: String?
    let requiresSign: Int?
    let downloads: Int?
}

struct AppListResult: Decodable {
    let list: [AppItem]
    let total: Int?
    let page: Int?
    let categories: [CategoryItem]?
}

struct CategoryItem: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let count: Int
}

// MARK: - 软件源

struct SourceItem: Decodable, Identifiable {
    let id: Int
    let name: String
    let url: String
    let icon: String?
    let description: String?
}

struct SourceListResult: Decodable {
    let list: [SourceItem]
}

/// 第三方软件源 JSON 结构（兼容常见 repo.json）
/// 用户自己保存的软件源（本地持久化）
struct RepoSource: Codable, Identifiable, Equatable {
    var id: String { url }
    var name: String
    var bundleId: String
    var url: String
    var icon: String
    var isBuiltin: Bool = false
}

/// 未签名应用（从软件源下载或本地导入，等待签名）
struct PendingApp: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var bundleId: String
    var version: String
    var size: Int
    var icon: String
    var fileName: String
    var addedAt: String
    /// 来源：local=本机导入，download=软件源下载
    var origin: String? = nil
    /// 从 IPA 里自动读到的信息
    var exeName: String? = nil
    var minOS: String? = nil
    /// 从 IPA 里抽出来的本地图标 PNG 路径
    var iconPath: String? = nil
}

/// 已签名产物（Documents/Signed/<名字>-<时间戳>.ipa）
struct SignedItem: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    var name: String
    var bundleId: String
    var version: String
    var iconPath: String?
    var modifyOnly: Bool
}

/// 已上传的插件（dylib / deb 等）
struct PluginFile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var fileName: String
    var size: Int
    var addedAt: String
}

/// App「工具 → 插件库」的外链插件（与后台插件库同步）
struct PluginLibraryItem: Decodable, Identifiable, Equatable {
    let id: Int
    let name: String
    let category: String
    let description: String
    let url: String
    /// 外链分享访问码（天翼云等个人分享的提取码），没有就是空
    let code: String?
    /// 服务端已缓存的文件大小（字节）
    let size: Int?
    /// 服务端是否已经有本地副本（有的话 App 下载很快）
    let local: Bool?
    /// 服务端缓存的文件名
    let fileName: String?

    var accessCode: String {
        (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasLocalCopy: Bool {
        local ?? false
    }

    var remoteSize: Int64 {
        Int64(size ?? 0)
    }
}

struct PluginLibraryPayload: Decodable {
    let categories: [String]?
    let items: [PluginLibraryItem]?
    /// 插件库与软件源共用同一套 UDID 解锁
    let needUnlock: Bool?
    let unlocked: Bool?
    let udid: String?
    let unlockUrl: String?

    enum CodingKeys: String, CodingKey {
        case categories, items, unlocked, udid
        case needUnlock = "need_unlock"
        case unlockUrl = "unlock_url"
    }

    var locked: Bool { (needUnlock ?? false) && !(unlocked ?? true) }
}

struct UnlockCodeResult: Decodable {
    let ok: Bool
    let message: String
}

struct RepoDocument: Decodable {
    let name: String?
    let bundleId: String?
    let icon: String?
    let description: String?
    let apps: [RepoApp]?
    /// 源里被拉黑下架的应用数量（服务端可选字段）
    let blackCount: Int?
    /// 源总应用数（部分源用 app_count / count）
    let appCount: Int?
    /// 源是否已解锁（嗨签类源：0=未解锁，只能查看不能下载）
    let locked: Bool?
    /// 软件源按「本机 UDID」判断的解锁状态。1=源站已登记该设备，0=未登记
    let unlocked: Bool?
    /// 未解锁时的源站激活地址
    let unlockUrl: String?
    /// 源提示信息（刷新时间 / 到期时间等）
    let message: String?
    let sourceUrl: String?
    /// 本机 UDID 在源站的解锁到期时间（服务端可选字段）
    let expireAt: String?

    enum CodingKeys: String, CodingKey {
        case name, icon, iconURL, icon_url, description, apps, blackCount, black, black_count, blacklist
        case bundleId, bundleid, bundle_id, identifier
        case appCount, app_count, count
        case locked, unlock, unlockURL, unlock_url
        case unlocked, unlockMsg, unlock_msg, expireAt, expire_at
        case message, sourceURL, source_url
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decode(String.self, forKey: .name)
        icon = (try? c.decode(String.self, forKey: .icon))
            ?? (try? c.decode(String.self, forKey: .iconURL))
            ?? (try? c.decode(String.self, forKey: .icon_url))
        description = (try? c.decode(String.self, forKey: .description))
            ?? (try? c.decode(String.self, forKey: .message))
        apps = try? c.decode([RepoApp].self, forKey: .apps)
        bundleId = (try? c.decode(String.self, forKey: .bundleId))
            ?? (try? c.decode(String.self, forKey: .bundleid))
            ?? (try? c.decode(String.self, forKey: .bundle_id))
            ?? (try? c.decode(String.self, forKey: .identifier))
        blackCount = (try? c.decode(Int.self, forKey: .blackCount))
            ?? (try? c.decode(Int.self, forKey: .black))
            ?? (try? c.decode(Int.self, forKey: .black_count))
            ?? (try? c.decode(Int.self, forKey: .blacklist))
        appCount = (try? c.decode(Int.self, forKey: .appCount))
            ?? (try? c.decode(Int.self, forKey: .app_count))
            ?? (try? c.decode(Int.self, forKey: .count))
        var isLocked: Bool? = nil
        if let b = try? c.decode(Bool.self, forKey: .locked) {
            isLocked = b
        } else if let i = try? c.decode(Int.self, forKey: .locked) {
            isLocked = i != 0
        } else if let str = try? c.decode(String.self, forKey: .locked) {
            isLocked = (str == "1" || str.lowercased() == "true")
        }
        locked = isLocked

        var isUnlocked: Bool? = nil
        if let b = try? c.decode(Bool.self, forKey: .unlocked) {
            isUnlocked = b
        } else if let i = try? c.decode(Int.self, forKey: .unlocked) {
            isUnlocked = i != 0
        } else if let str = try? c.decode(String.self, forKey: .unlocked) {
            isUnlocked = ["1", "true", "yes", "已解锁", "unlocked"].contains(str.lowercased())
        }
        unlocked = isUnlocked

        unlockUrl = (try? c.decode(String.self, forKey: .unlockURL))
            ?? (try? c.decode(String.self, forKey: .unlock_url))
            ?? (try? c.decode(String.self, forKey: .unlock))
        message = try? c.decode(String.self, forKey: .message)
        sourceUrl = (try? c.decode(String.self, forKey: .sourceURL))
            ?? (try? c.decode(String.self, forKey: .source_url))
        expireAt = (try? c.decode(String.self, forKey: .expireAt))
            ?? (try? c.decode(String.self, forKey: .expire_at))
    }

    /// 只认软件源自己返回的 UDID 状态；源没给就不在 App 里猜
    var deviceLocked: Bool {
        // 源级 locked 优先：公开源即使本机没登记，也不能把整个源锁死
        if let locked { return locked }
        if let unlocked { return !unlocked }
        return false
    }

    var deviceStateText: String {
        if let unlocked { return unlocked ? "已解锁" : "未解锁" }
        return "未知"
    }
}

struct RepoApp: Decodable, Identifiable {
    var id: String { (bundleId ?? name) + (version ?? "") + (url ?? "") }
    let name: String
    let bundleId: String?
    let version: String?
    let icon: String?
    let url: String?
    let size: Int?
    let description: String?
    let requiresSign: Bool?
    let category: String?
    let updated: String?
    /// 嗨签类源：应用被锁定时没有下载地址，需要先解锁源
    let locked: Bool
    /// 软件源给出的「本机 UDID 是否已解锁」状态。nil 表示源没有明确给出
    let udidUnlocked: Bool?

    var udidStateText: String {
        guard let udidUnlocked else { return "未知" }
        return udidUnlocked ? "已解锁" : "未解锁"
    }

    enum CodingKeys: String, CodingKey {
        case name, bundleId, bundleid, bundle_id, bundleIdentifier
        case version, icon, iconURL, icon_url
        case url, download, downloadURL, download_url
        case size, sizeText, size_text
        case description, localizedDescription, versionDescription
        case requiresSign, category
        case categoryName, category_name, categoryTitle, category_title
        case genre, typeName, type_name, appType, app_type, type
        case updated, updatedAt, updated_at, versionDate
        case locked, lock, isNeedLock, is_need_lock
        case udidUnlocked, udid_unlocked, deviceUnlocked, device_unlocked
        case unlocked, isUnlocked, is_unlocked
        case isUdidUnlocked, is_udid_unlocked, udidStatus, udid_status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        name = (try? c.decode(String.self, forKey: .name)) ?? "未命名"

        bundleId = (try? c.decode(String.self, forKey: .bundleId))
            ?? (try? c.decode(String.self, forKey: .bundleid))
            ?? (try? c.decode(String.self, forKey: .bundle_id))
            ?? (try? c.decode(String.self, forKey: .bundleIdentifier))

        version = try? c.decode(String.self, forKey: .version)

        icon = (try? c.decode(String.self, forKey: .icon))
            ?? (try? c.decode(String.self, forKey: .iconURL))
            ?? (try? c.decode(String.self, forKey: .icon_url))

        // 下载地址：不同源字段不一致，空串视为没有
        var link: String? = nil
        for key in [CodingKeys.url, CodingKeys.download, CodingKeys.downloadURL, CodingKeys.download_url] {
            if let v = try? c.decode(String.self, forKey: key) {
                let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { link = t; break }
            }
        }
        url = link

        // 体积：兼容 sizeText（"12.5 MB"）、字符串 size（"12345678"）和字节整数
        var bytes: Int? = nil
        let text = (try? c.decode(String.self, forKey: .sizeText))
            ?? (try? c.decode(String.self, forKey: .size_text))
        if let text, !text.isEmpty {
            bytes = RepoApp.parseSize(text)
        }
        if bytes == nil, let s = try? c.decode(String.self, forKey: .size) {
            bytes = RepoApp.parseSize(s)
        }
        if bytes == nil, let n = try? c.decode(Int.self, forKey: .size), n > 0 {
            bytes = n
        }
        if bytes == nil, let d = try? c.decode(Double.self, forKey: .size), d > 0 {
            bytes = Int(d)
        }
        size = bytes

        description = (try? c.decode(String.self, forKey: .description))
            ?? (try? c.decode(String.self, forKey: .localizedDescription))
            ?? (try? c.decode(String.self, forKey: .versionDescription))

        requiresSign = try? c.decode(Bool.self, forKey: .requiresSign)

        // 分类字段有字符串、数组、对象三种写法，也兼容 categoryName / typeName / app_type
        var parsedCategory: String? = nil
        if let s = try? c.decode(String.self, forKey: .category), !s.isEmpty {
            parsedCategory = s
        } else if let arr = try? c.decode([String].self, forKey: .category), let first = arr.first {
            parsedCategory = first
        } else if let obj = try? c.decode([String: String].self, forKey: .category) {
            parsedCategory = obj["name"] ?? obj["title"] ?? obj["category"]
        }
        if parsedCategory == nil {
            for key in [CodingKeys.categoryName, .category_name, .categoryTitle,
                        .category_title, .genre, .typeName, .type_name] {
                if let s = try? c.decode(String.self, forKey: key),
                   !s.isEmpty, s != "0", s != "1" {
                    parsedCategory = s
                    break
                }
            }
        }
        if parsedCategory == nil {
            let appType = (try? c.decode(Int.self, forKey: .appType))
                ?? (try? c.decode(Int.self, forKey: .app_type))
            if let appType {
                // 常见源：0=普通应用，1=游戏
                parsedCategory = appType == 1 ? "游戏" : "应用"
            }
        }
        if parsedCategory == nil, let type = try? c.decode(Int.self, forKey: .type) {
            parsedCategory = type == 1 ? "游戏" : "应用"
        }
        category = parsedCategory ?? Self.categoryFromName(name)

        updated = (try? c.decode(String.self, forKey: .updated))
            ?? (try? c.decode(String.self, forKey: .updatedAt))
            ?? (try? c.decode(String.self, forKey: .updated_at))
            ?? (try? c.decode(String.self, forKey: .versionDate))

        var isLocked = false
        if let b = try? c.decode(Bool.self, forKey: .locked) {
            isLocked = b
        } else if let i = try? c.decode(Int.self, forKey: .locked) {
            isLocked = i != 0
        } else if let i = try? c.decode(Int.self, forKey: .isNeedLock) {
            isLocked = i != 0
        } else if let i = try? c.decode(Int.self, forKey: .is_need_lock) {
            isLocked = i != 0
        } else if let str = try? c.decode(String.self, forKey: .locked) {
            isLocked = (str == "1" || str.lowercased() == "true")
        }
        locked = isLocked

        // UDID 解锁状态完全以软件源的下发为准，App 不自行推断
        var explicitUnlock: Bool? = nil
        for key in [CodingKeys.udidUnlocked, .udid_unlocked, .deviceUnlocked, .device_unlocked,
                    .unlocked, .isUnlocked, .is_unlocked, .isUdidUnlocked, .is_udid_unlocked] {
            if let b = try? c.decode(Bool.self, forKey: key) {
                explicitUnlock = b
                break
            }
            if let i = try? c.decode(Int.self, forKey: key) {
                explicitUnlock = i != 0
                break
            }
            if let s = try? c.decode(String.self, forKey: key) {
                let t = s.lowercased()
                if ["1", "true", "yes", "unlocked", "已解锁"].contains(t) {
                    explicitUnlock = true
                    break
                }
                if ["0", "false", "no", "locked", "未解锁"].contains(t) {
                    explicitUnlock = false
                    break
                }
            }
        }
        if explicitUnlock == nil {
            if let s = try? c.decode(String.self, forKey: .udidStatus) {
                let t = s.lowercased()
                if t.contains("未解锁") || t.contains("locked") { explicitUnlock = false }
                else if t.contains("已解锁") || t.contains("unlocked") { explicitUnlock = true }
            } else if let s = try? c.decode(String.self, forKey: .udid_status) {
                let t = s.lowercased()
                if t.contains("未解锁") || t.contains("locked") { explicitUnlock = false }
                else if t.contains("已解锁") || t.contains("unlocked") { explicitUnlock = true }
            }
        }
        // 源明确给出下载地址，说明该源已经允许本机下载；明确标锁定时则为未解锁
        if explicitUnlock == nil {
            if isLocked { explicitUnlock = false }
            else if link != nil { explicitUnlock = true }
        }
        udidUnlocked = explicitUnlock
    }

    /// 把 "12.5 MB" / "1.2GB" / "12345678" 统一换算成字节
    static func parseSize(_ raw: String) -> Int? {
        var s = raw.lowercased()
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "字节", with: "b")
        guard !s.isEmpty else { return nil }
        if let n = Int(s) { return n > 0 ? n : nil }
        if let d = Double(s) { return d > 0 ? Int(d) : nil }
        s = s.replacingOccurrences(of: "bytes", with: "b")
        let units: [(String, Double)] = [("gb", 1024.0 * 1024.0 * 1024.0),
                                         ("g", 1024.0 * 1024.0 * 1024.0),
                                         ("mb", 1024.0 * 1024.0),
                                         ("m", 1024.0 * 1024.0),
                                         ("kb", 1024.0),
                                         ("k", 1024.0),
                                         ("b", 1.0)]
        for (unit, scale) in units where s.hasSuffix(unit) {
            let numberPart = String(s.dropLast(unit.count))
            if let d = Double(numberPart), d > 0 { return Int(d * scale) }
        }
        let digits = s.filter { "0123456789.".contains($0) }
        if let d = Double(digits), d > 0 { return Int(d) }
        return nil
    }

    /// 源完全不返回分类时，按名称做兜底，避免列表里全部挤在「未分类」
    static func categoryFromName(_ name: String) -> String {
        let n = name.lowercased()
        let rules: [(String, [String])] = [
            ("社交", ["微信", "qq", "钉钉", "小红书", "微博", "抖音", "陌陌", "探探", "telegram", "whatsapp"]),
            ("影音", ["视频", "音乐", "影视", "爱奇艺", "优酷", "腾讯视频", "哔哩", "bilibili", "网易云", "酷狗", "播放器"]),
            ("游戏", ["游戏", "王者", "和平精英", "原神", "崩坏", "steam", "game"]),
            ("工具", ["签名", "证书", "工具", "文件", "助手", "清理", "浏览器", "输入法", "快捷", "检测", "测试"])
        ]
        for (category, words) in rules where words.contains(where: { n.contains($0) }) {
            return category
        }
        return "其他"
    }
}

// MARK: - 签名

struct UploadResult: Decodable {
    let uploadId: String
    let name: String
    let bundleId: String?
    let version: String?
    let build: String?
    let size: Int?
    let sizeText: String?
    let icon: String?
    let hasWatch: Bool?
}

struct PluginExtractItem: Decodable, Identifiable, Equatable {
    let name: String
    let group: String
    let size: Int
    let url: String
    var id: String { url }
}

struct PluginExtractResult: Decodable {
    let uploadId: String
    let items: [PluginExtractItem]
    let message: String?
}

struct TaskItem: Decodable, Identifiable {
    let taskId: Int
    let name: String?
    let bundleId: String?
    let version: String?
    let status: String
    let progress: Int?
    let message: String?
    let size: Int?
    let sizeText: String?
    let createdAt: String?
    let expireAt: String?
    let ipaUrl: String?
    let plistUrl: String?
    let installUrl: String?
    let md5: String?
    let removeProvision: Int?

    var id: Int { taskId }

    var isFinished: Bool { status == "success" || status == "failed" }
    var statusText: String {
        switch status {
        case "pending": return "排队中"
        case "signing": return "签名中"
        case "success": return "已签名"
        case "failed": return "失败"
        default: return status
        }
    }
}

struct SignCreateResult: Decodable {
    let taskId: Int
    let token: String?
    let status: String?
    let message: String?
}

struct TaskListResult: Decodable {
    let list: [TaskItem]
}

struct NoticeListResult: Decodable {
    let list: [NoticeItem]
}

struct UDIDResult: Decodable {
    let udid: String?
    let profileUrl: String?
}


// MARK: - 客户端版本更新

struct AppUpdate: Decodable, Identifiable {
    let hasUpdate: Bool
    let version: String?
    let build: String?
    let note: String?
    let url: String?
    let force: Int?

    var id: String { "\(version ?? "")-\(build ?? "")" }
    var isForce: Bool { (force ?? 0) != 0 }
    var displayVersion: String { version ?? "新版本" }
    var installURL: URL? {
        let raw = (url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return nil }
        return URL(string: raw)
    }

    /// 直连更新包地址：带 build 和随机参数，避开 iOS / CDN 对同一 URL 的旧包缓存
    /// （以前清单和 ipa 都是固定地址，系统很容易把上一版的包又装一遍）
    var packageURL: URL? {
        let b = (build ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let t = Int(Date().timeIntervalSince1970)
        return URL(string: "https://sign.yixsc.cn/update/ipa?v=\(b)&t=\(t)")
    }
}

// MARK: - 发卡商城

struct ShopProduct: Decodable, Identifiable {
    let id: Int
    let name: String
    let type: String?
    let typeName: String?
    let price: Double?
    let priceText: String?
    let days: Int?
    let stock: Int?
    let unlimited: Bool?
    let soldOut: Bool?
    let icon: String?
    let badge: String?
    let description: String?
}

struct ShopListPayload: Decodable {
    let list: [ShopProduct]
    let payNote: String?
    let contact: String?
    let notice: String?
}

struct ShopOrder: Decodable, Identifiable {
    let orderNo: String
    let productName: String
    let productType: String?
    let typeName: String?
    let price: Double?
    let priceText: String?
    let status: String?
    let statusName: String?
    let secret: String?
    let udid: String?
    let createdAt: String?

    var id: String { orderNo }
    var isPending: Bool { (status ?? "") == "pending" }
    var isDelivered: Bool { (status ?? "") == "delivered" }
}

struct ShopOrdersPayload: Decodable {
    let list: [ShopOrder]
    let payNote: String?
    let contact: String?
}

struct ShopOrderResult: Decodable {
    let order: ShopOrder?
    let payNote: String?
    let contact: String?
}

// MARK: - P12 签名 MobileConfig

struct MobileConfigSignResult: Decodable {
    let filename: String
    let size: Int?
    let data: String
}
