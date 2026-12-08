//
//  AppState.swift
//  艺祥签
//
//  全局状态：配置、用户、应用库、证书、签名任务
//

import Foundation
import SwiftUI
import UIKit
import CoreFoundation
import LocalAuthentication

/// 读取系统私有设备信息（MobileGestalt）。本 App 走企业/侧载分发，
/// 不经过 App Store，因此可以读取序列号、Wi-Fi/蓝牙地址等公开 API 拿不到的字段。
private enum MobileGestalt {
    static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MobileGestalt.framework/MobileGestalt",
        RTLD_LAZY
    )

    static func string(_ key: String) -> String? {
        guard let handle, let symbol = dlsym(handle, "MGCopyAnswer") else { return nil }
        typealias AnswerFunc = @convention(c) (CFString) -> Unmanaged<CFTypeRef>?
        let answer = unsafeBitCast(symbol, to: AnswerFunc.self)
        guard let value = answer(key as CFString)?.takeRetainedValue() else { return nil }
        if let str = value as? String, !str.isEmpty { return str }
        if let num = value as? NSNumber { return num.stringValue }
        return nil
    }
}

enum DeviceInfo {
    static var idfv: String {
        UIDevice.current.identifierForVendor?.uuidString ?? "unknown-device"
    }

    /// sysctl 字符串读取，iOS 26 上 uname 可能只剩 "iPhone"，这里补 hw.machine / hw.model
    private static func sysctlString(_ key: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }
        let text = String(cString: value).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static var hardware: String {
        // 先读 hw.machine / hw.model，iOS 26 上这两个仍可能返回 iPhone17,1 这类标识
        if let machine = sysctlString("hw.machine"), machine.contains(",") {
            return machine
        }
        if let model = sysctlString("hw.model"), model.contains(",") {
            return model
        }
        // 再试 ProductType（如 iPhone18,1）
        if let product = MobileGestalt.string("ProductType"), !product.isEmpty, product.contains(",") {
            return product
        }
        // iOS 26 本机接口被限制时，用获取 UDID 时描述文件回传的 PRODUCT 兜底
        let reported = UdidFetcher.shared.product.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reported.isEmpty, reported.contains(",") { return reported }
        var sys = utsname()
        uname(&sys)
        let mirror = Mirror(reflecting: sys.machine)
        let identifier = mirror.children.reduce(into: "") { partial, item in
            if let value = item.value as? String { partial += value }
        }
        let clean = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "iPhone" : clean
    }

    static var system: String {
        "iOS \(UIDevice.current.systemVersion)"
    }

    static var summary: String {
        "\(hardware) \(system)"
    }

    /// 设备名称（设置 → 通用 → 关于本机 里那个名字）
    static var deviceName: String {
        UIDevice.current.name
    }

    static var deviceType: String {
        switch UIDevice.current.userInterfaceIdiom {
        case .phone: return "iPhone"
        case .pad: return "iPad"
        case .mac: return "Mac（兼容模式）"
        case .tv: return "Apple TV"
        case .carPlay: return "CarPlay"
        default: return "未知"
        }
    }

    private static let modelMap: [String: String] = [
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
        "iPad13,4": "iPad Pro 11 (M1)", "iPad13,8": "iPad Pro 12.9 (M1)", "iPad14,3": "iPad Pro 11 (M2)", "iPad14,5": "iPad Pro 12.9 (M2)",
        "iPad12,1": "iPad 9", "iPad13,18": "iPad 10", "iPad14,8": "iPad Air 11 (M2)", "iPad14,10": "iPad Air 13 (M2)"
    ]

    static func modelName(for hardware: String) -> String {
        modelMap[hardware] ?? hardware
    }

    /// 机型（硬件标识）对应的常见名称，未收录的直接显示标识
    static var modelName: String {
        // 优先读取系统的市场名称（例如 iPhone 17 Pro、iPhone 17 Pro Max）
        if let marketing = MobileGestalt.string("MarketingProductName"),
           !marketing.isEmpty, marketing != "iPhone", marketing != "iPad" {
            return marketing
        }
        let mapped = modelName(for: hardware)
        if mapped != hardware { return mapped }
        if let product = MobileGestalt.string("ProductType"), !product.isEmpty {
            return modelName(for: product)
        }
        let reported = UdidFetcher.shared.product
        if !reported.isEmpty, reported != "iPhone", reported != "iPad" {
            return modelName(for: reported)
        }
        return mapped
    }

    static var cpu: String {
        "\(hardware) · \(ProcessInfo.processInfo.processorCount) 核"
    }

    static var memory: String {
        ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
    }

    static var disk: String {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity else { return "未知" }
        let free = v.volumeAvailableCapacityForImportantUsage ?? 0
        let totalText = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
        let freeText = ByteCountFormatter.string(fromByteCount: Int64(free), countStyle: .file)
        return "共 \(totalText) · 可用 \(freeText)"
    }

    static var screen: String {
        let b = UIScreen.main.bounds
        let scale = UIScreen.main.scale
        return "\(Int(b.width * scale)) × \(Int(b.height * scale)) @\(Int(scale))x"
    }

    static var battery: String {
        let d = UIDevice.current
        let was = d.isBatteryMonitoringEnabled
        d.isBatteryMonitoringEnabled = true
        defer { d.isBatteryMonitoringEnabled = was }
        let level = d.batteryLevel < 0 ? "未知" : "\(Int(d.batteryLevel * 100))%"
        let state: String
        switch d.batteryState {
        case .charging: state = "充电中"
        case .full: state = "已充满"
        case .unplugged: state = "未充电"
        default: state = "未知"
        }
        return "\(level) · \(state)"
    }

    /// 序列号（优先 MobileGestalt；iOS 26 受限时再从 IOKit 平台专家设备读取）
    static var serialNumber: String {
        for key in ["SerialNumber", "SerialNo", "SerialNumberString", "serial-number"] {
            if let value = MobileGestalt.string(key),
               !value.isEmpty, value != "—" {
                return value
            }
        }
        if let value = sysctlString("kern.serial"), !value.isEmpty {
            return value
        }
        if let value = ioPlatformSerial(), !value.isEmpty {
            return value
        }
        // 最后用描述文件回传的序列号（服务器 udid_post.php 会记录 SERIAL 字段）
        let reported = UdidFetcher.shared.serial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reported.isEmpty { return reported }
        return "—"
    }

    /// 通过 IOKit 读 IOPlatformSerialNumber（越狱/ sideload 环境可用，公开 API 拿不到）
    private static func ioPlatformSerial() -> String? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return nil
        }
        defer { dlclose(handle) }

        typealias MatchingFn = @convention(c) (UnsafePointer<CChar>) -> CFMutableDictionary?
        typealias GetServiceFn = @convention(c) (UInt32, CFMutableDictionary?) -> UInt32
        typealias CreatePropertyFn = @convention(c) (UInt32, CFString, CFAllocator?, UInt32) -> CFTypeRef?
        typealias ReleaseFn = @convention(c) (UInt32) -> Int32

        guard let mPtr = dlsym(handle, "IOServiceMatching"),
              let gPtr = dlsym(handle, "IOServiceGetMatchingService"),
              let cPtr = dlsym(handle, "IORegistryEntryCreateCFProperty"),
              let rPtr = dlsym(handle, "IOObjectRelease") else {
            return nil
        }
        let matching = unsafeBitCast(mPtr, to: MatchingFn.self)
        let getService = unsafeBitCast(gPtr, to: GetServiceFn.self)
        let createProperty = unsafeBitCast(cPtr, to: CreatePropertyFn.self)
        let release = unsafeBitCast(rPtr, to: ReleaseFn.self)

        guard let dict = matching("IOPlatformExpertDevice") else { return nil }
        let service = getService(0, dict)
        guard service != 0 else { return nil }
        defer { _ = release(service) }

        guard let key = CFStringCreateWithCString(nil, "IOPlatformSerialNumber", CFStringBuiltInEncodings.UTF8.rawValue),
              let value = createProperty(service, key, nil, 0) else {
            return nil
        }
        let text = value as? String
        return text?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 产品类型，例如 iPhone17,1
    static var productType: String {
        MobileGestalt.string("ProductType") ?? hardware
    }

    /// Wi-Fi MAC（en0）
    static var wifiAddress: String {
        MobileGestalt.string("WiFiAddress") ?? "—"
    }

    /// 蓝牙 MAC
    static var bluetoothAddress: String {
        MobileGestalt.string("BluetoothAddress") ?? "—"
    }

    /// IMEI（仅蜂窝版设备有）
    static var imei: String {
        MobileGestalt.string("InternationalMobileEquipmentIdentity") ?? "—"
    }

    /// MEID
    static var meid: String {
        MobileGestalt.string("MobileEquipmentIdentifier") ?? "—"
    }

    /// 芯片唯一 ID（ECID）
    static var ecid: String {
        guard let raw = MobileGestalt.string("UniqueChipID"), let n = UInt64(raw) else { return "—" }
        return String(format: "%016llX", n)
    }

    /// 设备颜色（部分机型返回 human-readable 字符串）
    static var deviceColor: String {
        MobileGestalt.string("DeviceColor") ?? "—"
    }

    /// 销售地区/国家代码
    static var regionInfo: String {
        MobileGestalt.string("RegionCode") ?? "—"
    }

    static var language: String {
        Locale.preferredLanguages.first ?? "未知"
    }

    static var timeZone: String {
        TimeZone.current.identifier
    }

    static var bootTime: String {
        let up = ProcessInfo.processInfo.systemUptime
        let date = Date().addingTimeInterval(-up)
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: date)
    }

    static var systemName: String {
        UIDevice.current.systemName
    }

    static var systemVersion: String {
        UIDevice.current.systemVersion
    }

    static var processorArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    static var cpuCores: String {
        "\(ProcessInfo.processInfo.processorCount)"
    }

    static var screenResolution: String {
        let b = UIScreen.main.bounds
        let scale = UIScreen.main.scale
        return "\(Int(b.width * scale)) × \(Int(b.height * scale))"
    }

    static var screenScale: String {
        String(format: "%.1fx", UIScreen.main.scale)
    }

    static var brightness: String {
        let value = UIScreen.main.brightness
        return "\(Int(round(value * 100)))%"
    }

    static var appName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.infoDictionary?["CFBundleName"] as? String
            ?? "艺祥签"
    }

    static var bundleId: String {
        Bundle.main.bundleIdentifier ?? "com.yxqsign.app"
    }

    static var isJailbroken: Bool {
        let paths = [
            "/Applications/Cydia.app",
            "/Applications/Sileo.app",
            "/Applications/Zebra.app",
            "/Library/MobileSubstrate/MobileSubstrate.dylib",
            "/bin/bash",
            "/usr/sbin/sshd",
            "/etc/apt",
            "/private/var/lib/apt",
            "/private/jailbreak.txt"
        ]
        return paths.contains { FileManager.default.fileExists(atPath: $0) }
    }

    static var jailbreakStatus: String {
        isJailbroken ? "已越狱" : "未越狱"
    }

    static var passcodeStatus: String {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            return "已设置"
        }
        return "未设置 / 无法检测"
    }

    static var screenLockStatus: String {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            return "已开启（Face ID / Touch ID）"
        }
        return passcodeStatus == "已设置" ? "已开启" : "需手动确认"
    }
}

struct Toast: Identifiable {
    let id = UUID()
    let text: String
    let isError: Bool
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var config: ServerConfig?
    @Published var user: UserPayload?

    @Published var apps: [AppItem] = []
    @Published var categories: [CategoryItem] = []
    @Published var certs: [CertItem] = []
    @Published var tasks: [TaskItem] = []
    @Published var sources: [SourceItem] = []
    @Published var notices: [NoticeItem] = []

    @Published var isLoadingApps = false
    @Published var keyword = ""
    @Published var selectedCategory = "全部"
    /// 全局选中的签名证书：签名页、文件安装、快速签名共用同一张，避免「设置里选了 A、装的时候偷偷用 B」
    @Published var selectedCertId: String? = UserDefaults.standard.string(forKey: "yxq.selectedCertId") {
        didSet { UserDefaults.standard.set(selectedCertId, forKey: "yxq.selectedCertId") }
    }

    @Published var uploadingProgress: Double = 0
    @Published var currentTask: TaskItem?
    @Published var isSigning = false

    @Published var toast: Toast?
    @Published var fatalError: String?
    /// true = 当前处于离线模式（连不上服务端，使用本地缓存）
    @Published var isOffline = false
    /// 服务端下发的新版本信息（非空即代表需要提示更新）
    @Published var appUpdate: AppUpdate?
    /// 用户在本次启动中选择「稍后」后置位，避免反复弹窗（强制更新时忽略）
    @Published var updatePostponed = false
    /// 设备黑名单状态（nil = 还没查 / 查询失败）
    @Published var blacklist: BlacklistResult?
    @Published var blacklistChecking = false

    /// 账号登录/注册弹窗
    @Published var showAuth = false
    @Published var authReason = ""
    /// 注册成功后要自动继续的动作：udid = 继续获取本机 UDID
    @Published var authAction = ""

    var isRegistered: Bool {
        user?.registered == true || !(user?.username ?? "").isEmpty
    }

    var currentUdid: String {
        let server = user?.udid ?? ""
        return server.isEmpty ? UdidFetcher.shared.udid : server
    }

    func requestAuth(reason: String = "", action: String = "") {
        authReason = reason
        authAction = action
        showAuth = true
    }

    var blacklistBlocked: Bool { blacklist?.blocked == true }

    private let api = APIClient.shared
    private var bootstrapped = false
    /// 最近一次真正收到服务端响应的时间。单个接口失败不立刻判离线，避免误报。
    private var lastOnlineAt = Date()
    private var offlineTimer: Task<Void, Never>?

    init() {
        // 旧版本允许在 App 内改地址，这里清掉，统一以服务端下发为准
        UserDefaults.standard.removeObject(forKey: "yxq.apiBase")
        UserDefaults.standard.removeObject(forKey: "yxq.remoteBase")
        APIClient.shared.onConnectivity = { [weak self] online in
            Task { @MainActor in
                guard let self else { return }
                if online {
                    self.lastOnlineAt = Date()
                    self.isOffline = false
                    self.offlineTimer?.cancel()
                } else {
                    self.scheduleOfflineCheck()
                }
            }
        }
    }

    /// 连续 8 秒没有任何成功响应才显示离线，避免一个接口抖动就挂离线横幅
    @MainActor
    private func scheduleOfflineCheck() {
        offlineTimer?.cancel()
        offlineTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if Date().timeIntervalSince(self.lastOnlineAt) >= 8 {
                self.isOffline = true
            }
        }
    }

    // MARK: - 启动

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true
        await loadConfig()
        await loginIfNeeded()
        await refreshAll(showLoading: true)
        await checkAppUpdate()
    }

    /// 检查更新：服务端 /api/v1/version/check 是唯一来源，后台「版本」页发布即生效
    func checkAppUpdate() async {
        do {
            let res: AppUpdate = try await api.get(
                "/api/v1/version/check",
                query: ["platform": "ios", "version": AppEnv.appVersion, "build": AppEnv.appBuild])
            if res.hasUpdate {
                appUpdate = res
                updatePostponed = false
            } else {
                appUpdate = nil
            }
        } catch {
            print("version check error: \(error.localizedDescription)")
        }
    }

    func postponeUpdate() {
        updatePostponed = true
    }

    func loadConfig() async {
        do {
            let res: ServerConfig = try await api.get("/api/v1/config")
            config = res
            if let base = res.apiBase, AppEnv.applyServerBase(base) {
                // 后台改了客户端 API 地址：清掉旧服务器缓存与登录态，按新地址重连
                api.clearCache()
                api.setToken(nil)
                user = nil
                await loginIfNeeded(force: true)
                await refreshAll(showLoading: true)
            }
        } catch {
            // 配置失败不阻塞，登录时会给出更明确的提示
            print("config error: \(error.localizedDescription)")
        }
    }

    func loginIfNeeded(force: Bool = false) async {
        if !force, api.token != nil {
            if user != nil { return }
            // 已有 token：先用 /device/me 恢复账号，避免每次启动都被匿名设备注册覆盖
            do {
                let me: UserPayload = try await api.get("/api/v1/device/me")
                user = me
                fatalError = nil
                if !UdidFetcher.shared.udid.isEmpty, (me.udid ?? "").isEmpty {
                    await syncUdid(UdidFetcher.shared.udid)
                }
                return
            } catch let e as APIError {
                if case .unauthorized = e {
                    api.setToken(nil)
                } else {
                    return
                }
            } catch {
                return
            }
        }
        do {
            let udid = user?.udid ?? UdidFetcher.shared.udid
            let body: [String: Any] = [
                "idfv": DeviceInfo.idfv,
                "udid": udid,
                "model": DeviceInfo.hardware,
                "system": DeviceInfo.system,
                "serial": DeviceInfo.serialNumber == "—" ? "" : DeviceInfo.serialNumber,
                "product": DeviceInfo.productType,
            ]
            let res: RegisterResult = try await api.post("/api/v1/device/register", body: body)
            api.setToken(res.token)
            user = res.user
            fatalError = nil
        } catch {
            // 注册失败不等于离线：接口 4xx/5xx 也会走到这里，交给统一的连通性判断
            if let e = error as? APIError, case .network = e {
                scheduleOfflineCheck()
            }
            fatalError = nil
            print("register error: \(error.localizedDescription)")
        }
    }

    // MARK: - 账号

    func registerAccount(username: String, password: String, qqEmail: String, emailCode: String = "") async throws -> UserPayload {
        let res: RegisterResult = try await api.post("/api/v1/account/register", body: [
            "username": username,
            "password": password,
            "qq_email": qqEmail,
            "email_code": emailCode,
            "idfv": DeviceInfo.idfv,
            "model": DeviceInfo.hardware,
            "system": DeviceInfo.system,
        ])
        api.setToken(res.token)
        user = res.user
        return res.user
    }

    /// 修改账号名 / 换绑 QQ 邮箱（换邮箱必须带验证码）
    func updateAccount(username: String, qqEmail: String, emailCode: String = "") async throws -> UserPayload {
        let res: AccountUpdateResult = try await api.post("/api/v1/account/update", body: [
            "username": username,
            "qq_email": qqEmail,
            "email_code": emailCode,
        ])
        user = res.user
        return res.user
    }

    /// 单本证书体检：把本地描述文件原文交给服务端，由服务端直接问 Apple 官方 OCSP。
    /// 不查任何证书站，也不涉及签名 / 安装 / 取 UDID —— 那三件事仍然全在本机。
    func inspectCert(_ cert: LocalCert, force: Bool = true) async throws -> CertInspectResult {
        let path = cert.provResolved
        guard !path.isEmpty, let data = FileManager.default.contents(atPath: path) else {
            throw NSError(domain: "yxq", code: 1, userInfo: [NSLocalizedDescriptionKey: "这张证书没有描述文件，无法检测"])
        }
        return try await api.post("/api/v1/cert/inspect", body: [
            "provision": data.base64EncodedString(),
            "udid": UdidFetcher.shared.udid,
            "force": force ? 1 : 0,
        ])
    }

    /// 发邮箱验证码。scene: register / rebind
    func sendEmailCode(_ email: String, scene: String) async throws -> String {
        let _: MailCodeResult = try await api.post("/api/v1/mail/send-code", body: [
            "email": email,
            "scene": scene,
        ])
        return "验证码已发到 \(email)，10 分钟内有效"
    }

    /// 服务端是否已开启邮箱验证码
    func mailEnabled() async -> Bool {
        struct R: Decodable { let enabled: Bool? }
        do {
            let r: R = try await api.get("/api/v1/mail/status")
            return r.enabled ?? false
        } catch { return false }
    }

    func loginAccount(username: String, password: String) async throws -> UserPayload {        let res: RegisterResult = try await api.post("/api/v1/account/login", body: [
            "username": username,
            "password": password,
            "idfv": DeviceInfo.idfv,
            "model": DeviceInfo.hardware,
            "system": DeviceInfo.system,
        ])
        api.setToken(res.token)
        user = res.user
        return res.user
    }

    func syncUdid(_ value: String) async {
        let udid = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !udid.isEmpty, api.token != nil, isRegistered else { return }
        do {
            let _: [String: String] = try await api.post("/api/v1/device/udid", body: [
                "udid": udid,
                "serial": DeviceInfo.serialNumber == "—" ? "" : DeviceInfo.serialNumber,
                "model": DeviceInfo.hardware,
                "system": DeviceInfo.system,
                "product": DeviceInfo.productType,
            ])
            if user?.udid != udid {
                user = UserPayload(
                    id: user?.id ?? 0,
                    nickname: user?.nickname ?? "",
                    udid: udid,
                    device: user?.device,
                    certCount: user?.certCount,
                    signedCount: user?.signedCount,
                    createdAt: user?.createdAt,
                    username: user?.username,
                    qqEmail: user?.qqEmail,
                    registered: user?.registered
                )
            }
            await autoImportCert(udid)
        } catch {
            print("sync udid error: \(error.localizedDescription)")
        }
    }

    /// 打开本机 UDID 描述文件页（Safari 访问 127.0.0.1，不经服务器）
    func openUdidInstallPage() {
        guard let url = UdidFetcher.shared.beginFetch() else {
            showToast(.init(text: "本机服务没起来，请稍后重试", isError: true))
            return
        }
        UIApplication.shared.open(url)
    }


    func refreshAll(showLoading: Bool = false) async {
        if showLoading { isLoadingApps = true }
        async let appsTask: Void = refreshApps()
        async let certsTask: Void = refreshCerts()
        async let tasksTask: Void = refreshTasks()
        async let sourcesTask: Void = refreshSources()
        _ = await (appsTask, certsTask, tasksTask, sourcesTask)
        isLoadingApps = false
    }

    // MARK: - 数据刷新

    func refreshApps() async {
        var query = ["page": "1", "page_size": "50"]
        if !keyword.isEmpty { query["keyword"] = keyword }
        if selectedCategory != "全部" { query["category"] = selectedCategory }
        do {
            let res: AppListResult = try await api.get("/api/v1/app/list", query: query)
            apps = res.list
            if let cats = res.categories {
                categories = cats
            }
        } catch {
            show(error)
        }
    }

    func refreshCerts() async {
        do {
            struct Wrap: Decodable { let list: [CertItem] }
            let res: Wrap = try await api.get("/api/v1/cert/list")
            certs = res.list
        } catch {
            show(error)
        }
    }

    func refreshTasks() async {
        do {
            let res: TaskListResult = try await api.get("/api/v1/sign/list")
            tasks = res.list
        } catch {
            show(error)
        }
    }

    func refreshSources() async {
        do {
            let res: SourceListResult = try await api.get("/api/v1/source/list")
            sources = res.list
        } catch {
            show(error)
        }
    }

    func refreshMe() async {
        do {
            let me: UserPayload = try await api.get("/api/v1/device/me")
            user = me
        } catch {
            show(error)
        }
    }

    func refreshNotices() async {
        do {
            let res: NoticeListResult = try await api.get("/api/v1/notice/list")
            notices = res.list
        } catch {
            show(error)
        }
    }

    // MARK: - 签名

    func upload(fileURL: URL) async throws -> UploadResult {
        uploadingProgress = 0
        let result = try await api.uploadIPA(fileURL: fileURL) { value in
            Task { @MainActor in self.uploadingProgress = value }
        }
        uploadingProgress = 1
        return result
    }

    func createTask(appId: Int? = nil, uploadId: String? = nil, certId: Int,
                    displayName: String? = nil, newBundleId: String? = nil,
                    removeProvision: Bool = false) async throws -> SignCreateResult {
        var body: [String: Any] = ["cert_id": certId, "options": [:]]
        if let appId { body["app_id"] = appId }
        if let uploadId { body["upload_id"] = uploadId }

        var options: [String: Any] = [:]
        if let displayName, !displayName.isEmpty { options["display_name"] = displayName }
        if let newBundleId, !newBundleId.isEmpty { options["bundle_id"] = newBundleId }
        options["remove_provision"] = removeProvision ? 1 : 0
        body["options"] = options

        return try await api.post("/api/v1/sign/create", body: body)
    }

    /// 轮询签名结果，最长 15 分钟
    func poll(taskId: Int) async throws -> TaskItem {
        let deadline = Date().addingTimeInterval(15 * 60)
        var last: TaskItem?
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let t: TaskItem = try await api.get("/api/v1/sign/status", query: ["task_id": "\(taskId)"])
            last = t
            currentTask = t
            if t.isFinished { return t }
        }
        if let last { return last }
        throw APIError.server("签名超时，请到「我的-签名记录」查看结果")
    }

    func deleteTask(_ id: Int) async {
        do {
            let _: EmptyPayload = try await api.post("/api/v1/sign/delete", body: ["task_id": id])
            await refreshTasks()
            showToast(.init(text: "已删除", isError: false))
        } catch {
            show(error)
        }
    }

    // MARK: - UDID

    func fetchUDID() async -> UDIDResult? {
        do {
            let res: UDIDResult = try await api.get("/api/v1/device/udid")
            let fetchedUdid = res.udid ?? ""
            if let udid = res.udid {
                user = UserPayload(
                    id: user?.id ?? 0, nickname: user?.nickname ?? "",
                    udid: udid, device: user?.device,
                    certCount: user?.certCount, signedCount: user?.signedCount, createdAt: user?.createdAt,
                    username: user?.username, qqEmail: user?.qqEmail, registered: user?.registered)
            }
            await autoImportCert(fetchedUdid)
            return res
        } catch {
            show(error)
            return nil
        }
    }

    /// 拿到本机 UDID 后，自动把这台设备在各证书站的证书全部拉下来导入。
    /// 以前只试 cert.suyunc.com / cer.ihyys.cn 两个站，且第一本成功就 return，
    /// 所以一个 UDID 有几本都只会自动导入一本。现在走和「刷新拉取」同一条多本通道。
    private func autoImportCert(_ udid: String) async {
        let clean = udid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !clean.isEmpty, api.token != nil else { return }
        // 换 key：旧版只导入一本就把这个标记置了 true，沿用旧 key 会永远不再自动拉第二本
        let doneKey = "yxq.autoCertAll.\(clean)"
        if UserDefaults.standard.bool(forKey: doneKey) { return }

        do {
            let list = try await api.pullCerts()
            InstallLog.shared.add("自动拉取：服务端返回 \(list.count) 本")
            var added = 0
            var existed = 0
            var failed = 0
            for c in list {
                let before = LocalCertStore.shared.items.count
                InstallLog.shared.add("自动拉到：\(c.name) · 证书站ID \(c.sourceId) · 到期 \(c.expireAt)")
                do {
                    _ = try LocalCertStore.shared.importPulled(c)
                    if LocalCertStore.shared.items.count > before { added += 1 } else { existed += 1 }
                } catch {
                    failed += 1
                    InstallLog.shared.add("自动入库失败：\(c.name) · \(error.localizedDescription)")
                }
            }
            InstallLog.shared.add("自动拉取结果：新增 \(added) · 已存在/合并 \(existed) · 失败 \(failed)")
            if added > 0 || existed > 0 {
                UserDefaults.standard.set(true, forKey: doneKey)
            }
            if added > 0 {
                var msg = "已自动导入 \(added) 本证书"
                if existed > 0 { msg += "，\(existed) 本已存在" }
                if failed > 0 { msg += "，\(failed) 本解析失败" }
                showToast(.init(text: msg, isError: false))
            } else if existed > 0 {
                showToast(.init(text: "本机已有这 \(existed) 本证书", isError: false))
            } else if failed > 0 {
                showToast(.init(text: "拉到 \(failed) 本但都解析失败，看运行日志", isError: true))
            } else {
                showToast(.init(text: "证书站没有这台设备的证书，可到「证书」页手动导入", isError: true))
            }
        } catch {
            InstallLog.shared.add("自动拉取失败：\(error.localizedDescription)")
            showToast(.init(text: "自动拉取证书失败：\(error.localizedDescription)", isError: true))
        }
    }

    // MARK: - 提示

    func show(_ error: Error) {
        // 后台刷新时的网络错误在离线状态下静默，避免反复打扰
        if isOffline, let e = error as? APIError, case .network = e { return }
        showToast(.init(text: error.localizedDescription, isError: true))
    }

    /// 需要联网的操作前调用；离线时提示并返回 false
    @discardableResult
    func requireOnline(_ action: String = "该操作") -> Bool {
        if isOffline {
            showToast(.init(text: "当前是离线模式，\(action)需要连接服务器，请检查网络后重试", isError: true))
            return false
        }
        return true
    }

    /// 拉黑校验：用本机 UDID 调服务端 /api/sign/blacklist-lookup
    @MainActor
    func refreshBlacklist() async {
        let udid = UdidFetcher.shared.udid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !udid.isEmpty else { return }
        blacklistChecking = true
        defer { blacklistChecking = false }
        if let r = await BlacklistChecker.shared.check(udid: udid) {
            blacklist = r
        }
    }

    func showToast(_ t: Toast) {
        ToastWindow.shared.relayout()
        toast = t
        // 报错文案更长，留久一点让人看完
        let ns: UInt64 = t.isError ? 5_000_000_000 : 2_400_000_000
        Task {
            try? await Task.sleep(nanoseconds: ns)
            if toast?.id == t.id { toast = nil }
        }
    }
}

// MARK: - 软件源本地存储（内置源由服务端后台下发）

struct DefaultSourceRemote: Decodable {
    let name: String?
    let bundleId: String?
    let url: String?
    let icon: String?

    enum CodingKeys: String, CodingKey { case name, bundleId, url, icon, bundleid, bundle_id }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        let camel = try c.decodeIfPresent(String.self, forKey: .bundleId)
        let lower = try c.decodeIfPresent(String.self, forKey: .bundleid)
        let snake = try c.decodeIfPresent(String.self, forKey: .bundle_id)
        bundleId = camel ?? lower ?? snake
        url = try c.decodeIfPresent(String.self, forKey: .url)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
    }
}

struct DefaultSourceEnvelope: Decodable {
    let code: Int?
    let data: DefaultSourceRemote?
}

@MainActor
final class RepoSourceStore: ObservableObject {
    static let shared = RepoSourceStore()

    /// 服务端未下发时的本地兜底
    static let fallback = RepoSource(name: "艺祥定制",
                                     bundleId: "com.appstore.yxdz",
                                     url: "http://dz.9-39.cn/appstore",
                                     icon: "http://dz.9-39.cn/attachment/2026-11-18/dmy821q0q9rbqmstkc.png",
                                     isBuiltin: true)

    private let itemsKey = "yxq.repo.sources"
    private let activeKey = "yxq.repo.active"
    private let builtinKey = "yxq.repo.builtin"

    @Published private(set) var items: [RepoSource] = []
    @Published var activeURL: String = RepoSourceStore.fallback.url

    init() {
        load()
    }

    /// 当前内置源：后台「系统设置 → 内置默认源」改完，App 下次启动/下拉刷新就跟着变
    var builtin: RepoSource {
        if let data = UserDefaults.standard.data(forKey: builtinKey),
           let s = try? JSONDecoder().decode(RepoSource.self, from: data),
           !s.url.isEmpty {
            return s
        }
        return RepoSourceStore.fallback
    }

    var active: RepoSource {
        items.first { $0.url == activeURL } ?? (items.first ?? builtin)
    }

    private func load() {
        // 旧版默认源（sign.yixsc.cn/appstore）已被替换成测试源：清掉本地旧的内置源记录
        if let data = UserDefaults.standard.data(forKey: builtinKey),
           let old = try? JSONDecoder().decode(RepoSource.self, from: data),
           old.url == "https://sign.yixsc.cn/appstore" {
            UserDefaults.standard.removeObject(forKey: builtinKey)
        }
        var list: [RepoSource] = [builtin]
        if let data = UserDefaults.standard.data(forKey: itemsKey),
           let saved = try? JSONDecoder().decode([RepoSource].self, from: data) {
            for s in saved where !s.isBuiltin {
                if !list.contains(where: { $0.url == s.url }) { list.append(s) }
            }
        }
        items = list
        let savedActive = UserDefaults.standard.string(forKey: activeKey) ?? ""
        activeURL = items.contains(where: { $0.url == savedActive }) ? savedActive : builtin.url
    }

    private func persist() {
        let data = try? JSONEncoder().encode(items.filter { !$0.isBuiltin })
        UserDefaults.standard.set(data, forKey: itemsKey)
        UserDefaults.standard.set(activeURL, forKey: activeKey)
    }

    func setActive(_ url: String) {
        activeURL = url
        persist()
    }

    @discardableResult
    func add(name: String, bundleId: String, url: String, icon: String) -> RepoSource? {
        var clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.lowercased().hasPrefix("http") { clean = "https://" + clean }
        guard !clean.isEmpty, URL(string: clean) != nil else { return nil }
        if let idx = items.firstIndex(where: { $0.url == clean }) {
            items[idx].name = name.isEmpty ? items[idx].name : name
            items[idx].bundleId = bundleId.isEmpty ? items[idx].bundleId : bundleId
            if !icon.isEmpty { items[idx].icon = icon }
            activeURL = clean
            persist()
            return items[idx]
        }
        let s = RepoSource(name: name.isEmpty ? "自定义源" : name,
                          bundleId: bundleId.isEmpty ? "com.appstore.custom" : bundleId,
                          url: clean, icon: icon)
        items.append(s)
        activeURL = clean
        persist()
        return s
    }

    func remove(_ url: String) {
        guard let s = items.first(where: { $0.url == url }), !s.isBuiltin else { return }
        items.removeAll { $0.url == url }
        if activeURL == url { activeURL = builtin.url }
        persist()
    }

    /// 从服务端拉取内置默认源（公开接口，不需要登录）
    func refreshDefault() async {
        let base = AppEnv.apiBaseURL.absoluteString
        guard let u = URL(string: base + "/api/v1/source/default") else { return }
        var req = URLRequest(url: u)
        req.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let env = try? JSONDecoder().decode(DefaultSourceEnvelope.self, from: data),
              let remote = env.data,
              let url = remote.url, !url.isEmpty else { return }
        applyBuiltin(name: remote.name?.isEmpty == false ? remote.name! : "艺祥定制",
                     bundleId: remote.bundleId?.isEmpty == false ? remote.bundleId! : "com.appstore.yxdz",
                     url: url,
                     icon: remote.icon ?? "")
    }

    private func applyBuiltin(name: String, bundleId: String, url: String, icon: String) {
        let old = builtin
        let fresh = RepoSource(name: name, bundleId: bundleId, url: url, icon: icon, isBuiltin: true)
        if let data = try? JSONEncoder().encode(fresh) {
            UserDefaults.standard.set(data, forKey: builtinKey)
        }
        items.removeAll { $0.isBuiltin }
        items.insert(fresh, at: 0)
        if activeURL == old.url || activeURL.isEmpty {
            activeURL = fresh.url
        }
        persist()
    }
}
// MARK: - 小工具

func shortDate(_ raw: String?) -> String {
    guard let raw, raw.count >= 16 else { return raw ?? "—" }
    return String(raw.prefix(16))
}

func nowText() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.string(from: Date())
}

func sizeTextOf(_ bytes: Int) -> String {
    guard bytes > 0 else { return "—" }
    return String(format: "%.2f MB", Double(bytes) / 1024.0 / 1024.0)
}

// MARK: - 下载任务（软件源 → 本机）

struct DownloadJob: Identifiable, Equatable, Codable {
    var id: String
    var name: String
    var icon: String
    var status: String     // 下载中 / 已暂停 / 已完成 / 失败
    var detail: String
    var at: String
    var progress: Double = 0
    /// 软件源里的下载直链，用于把列表卡片和下载任务对应起来
    var url: String? = nil
}

@MainActor
final class DownloadCenter: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadCenter()

    @Published var jobs: [DownloadJob] = []

    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private var continuations: [String: CheckedContinuation<URL, Error>] = [:]
    private var resumeFiles: [String: URL] = [:]
    private var pausing: Set<String> = []
    private var cancelling: Set<String> = []
    private let jobsKey = "yxq.download.jobs"

    private override init() {
        super.init()
        // 不再用 background session：旧版本的后台会话在 App 覆盖安装后仍指向旧沙盒路径，
        // 系统会直接报「无法创建文件」(NSURLErrorCannotCreateFile)。改用普通会话，失败原因也更明确。
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 900
        config.waitsForConnectivity = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        loadJobs()
    }

    @discardableResult
    func begin(name: String, icon: String, url: String? = nil) -> String {
        let job = DownloadJob(id: UUID().uuidString, name: name, icon: icon,
                              status: "下载中", detail: "0%", at: nowText(), progress: 0, url: url)
        jobs.insert(job, at: 0)
        persist()
        return job.id
    }

    func update(_ id: String, status: String, detail: String) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].status = status
        jobs[i].detail = detail
        persist()
    }

    /// 开始下载并等待完成；暂停后调用 resume 会继续同一个 continuation
    func download(url: URL, name: String, icon: String, onStart: ((String) -> Void)? = nil) async throws -> URL {
        let id = begin(name: name, icon: icon, url: url.absoluteString)
        let task = session.downloadTask(with: url)
        task.taskDescription = id
        tasks[id] = task
        return try await withCheckedThrowingContinuation { cont in
            continuations[id] = cont
            onStart?(id)
            if tasks[id] != nil {
                task.resume()
            }
        }
    }

    func pause(_ id: String) {
        guard let task = tasks[id], task.state == .running else { return }
        pausing.insert(id)
        update(id, status: "已暂停", detail: "正在暂停…")
        task.cancel(byProducingResumeData: { [weak self] data in
            guard let self else { return }
            Task { @MainActor in
                if let data {
                    let f = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(id).data")
                    try? data.write(to: f, options: .atomic)
                    self.resumeFiles[id] = f
                }
                self.update(id, status: "已暂停", detail: "点继续恢复")
            }
        })
    }

    func resume(_ id: String) {
        guard let dataURL = resumeFiles[id],
              let data = try? Data(contentsOf: dataURL),
              let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let task = session.downloadTask(withResumeData: data)
        task.taskDescription = id
        tasks[id] = task
        jobs[index].status = "下载中"
        jobs[index].detail = "继续下载…"
        persist()
        task.resume()
    }

    func cancel(_ id: String) {
        cancelling.insert(id)
        if let task = tasks[id] {
            task.cancel()
        }
        tasks[id] = nil
        if let f = resumeFiles.removeValue(forKey: id) {
            try? FileManager.default.removeItem(at: f)
        }
        if let cont = continuations.removeValue(forKey: id) {
            cont.resume(throwing: NSError(domain: "yxq", code: -999,
                                          userInfo: [NSLocalizedDescriptionKey: "已取消下载"]))
        }
        update(id, status: "已取消", detail: "已取消下载")
        persist()
    }

    func clearFinished() {
        jobs.removeAll { $0.status != "下载中" && $0.status != "已暂停" }
        persist()
    }

    var runningCount: Int { jobs.filter { $0.status == "下载中" }.count }

    // MARK: 持久化

    private func loadJobs() {
        guard let data = UserDefaults.standard.data(forKey: jobsKey),
              let list = try? JSONDecoder().decode([DownloadJob].self, from: data) else { return }
        jobs = list.map { j in
            var j = j
            if j.status == "下载中" { j.status = "已暂停"; j.detail = "App 重启后已中断，点继续重试" }
            return j
        }
        // 恢复断点文件（暂停时写在临时目录，App 重启后仍可续传）
        for j in jobs {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(j.id).data")
            if FileManager.default.fileExists(atPath: f.path) {
                resumeFiles[j.id] = f
            }
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(jobs) {
            UserDefaults.standard.set(data, forKey: jobsKey)
        }
    }

    private func jobIndex(_ id: String) -> Int? { jobs.firstIndex(where: { $0.id == id }) }

    // MARK: URLSessionDownloadDelegate

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor [weak self] in
            guard let self, let i = self.jobIndex(id) else { return }
            self.jobs[i].progress = p
            self.jobs[i].detail = "\(Int(p * 100))% · \(ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file))"
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        // 源站返回 404/302 到网页时，先拦下来，别把 HTML 当 IPA 存
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.tasks[id] = nil
                self.update(id, status: "失败", detail: "源站返回 HTTP \(http.statusCode)")
                if let cont = self.continuations.removeValue(forKey: id) {
                    cont.resume(throwing: APIError.network("源站返回 HTTP \(http.statusCode)，下载地址不可用"))
                }
            }
            return
        }
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("download-\(id).ipa")
        do {
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.copyItem(at: location, to: dst)
        } catch {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.tasks[id] = nil
                self.update(id, status: "失败", detail: "保存失败：\(error.localizedDescription)")
                if let cont = self.continuations.removeValue(forKey: id) {
                    cont.resume(throwing: APIError.network("保存下载文件失败：\(error.localizedDescription)"))
                }
            }
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.tasks[id] = nil
            self.pausing.remove(id)
            if let i = self.jobIndex(id) {
                self.jobs[i].status = "已完成"
                self.jobs[i].progress = 1
                self.jobs[i].detail = "已下载，加入应用队列"
            }
            if let cont = self.continuations.removeValue(forKey: id) {
                cont.resume(returning: dst)
            } else if let i = self.jobIndex(id) {
                // App 被系统重启后没有 continuation：直接按 IPA 内容补进未签名队列
                try? PendingAppStore.shared.add(fileURL: dst,
                                                name: self.jobs[i].name,
                                                bundleId: "", version: "1.0", size: 0,
                                                icon: self.jobs[i].icon, origin: "download")
                try? FileManager.default.removeItem(at: dst)
            }
            if let f = self.resumeFiles.removeValue(forKey: id) { try? FileManager.default.removeItem(at: f) }
            self.persist()
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription, let error else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.cancelling.contains(id) {
                self.cancelling.remove(id)
                self.tasks[id] = nil
                self.update(id, status: "已取消", detail: "已取消下载")
                return
            }
        }
        let ns = error as NSError
        let resumeData = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let message: String
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCannotCreateFile {
            message = "系统无法创建下载文件（旧后台下载缓存冲突或存储空间不足），请重试"
        } else {
            message = error.localizedDescription
        }
        let finalError = APIError.network(message)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.tasks[id] = nil
            if let resumeData {
                let f = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(id).data")
                try? resumeData.write(to: f, options: .atomic)
                self.resumeFiles[id] = f
                self.update(id, status: "已暂停", detail: "点继续恢复")
            } else if self.pausing.contains(id) {
                self.pausing.remove(id)
                self.update(id, status: "已暂停", detail: "点继续恢复")
            } else {
                self.update(id, status: "失败", detail: message)
                if let cont = self.continuations.removeValue(forKey: id) {
                    cont.resume(throwing: finalError)
                }
            }
        }
    }
}

// MARK: - 未签名应用（本地队列）

@MainActor
final class PendingAppStore: ObservableObject {
    static let shared = PendingAppStore()

    private let key = "yxq.pending.apps"
    @Published var items: [PendingApp] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([PendingApp].self, from: data) {
            items = saved
        }
        // 清掉文件已丢失的条目
        items.removeAll { !FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.fileName).path) }
        persist()
    }

    var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pending", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func url(for app: PendingApp) -> URL {
        dir.appendingPathComponent(app.fileName)
    }

    /// 把本地文件收进队列（自动从 IPA 读名称 / 图标 / bundleId / 版本）
    func add(fileURL: URL, name: String, bundleId: String, version: String, size: Int, icon: String, origin: String = "local") throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard fm.fileExists(atPath: fileURL.path) else {
            throw NSError(domain: "yxq", code: 2, userInfo: [NSLocalizedDescriptionKey: "下载文件不存在，请重试"])
        }
        let fileName = "\(UUID().uuidString).ipa"
        let dest = dir.appendingPathComponent(fileName)
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        do {
            try fm.copyItem(at: fileURL, to: dest)
        } catch {
            throw NSError(domain: "yxq", code: (error as NSError).code, userInfo: [
                NSLocalizedDescriptionKey: "无法写入应用目录：\(error.localizedDescription)"
            ])
        }

        // 有些软件源的下载地址会返回网页 / JSON（或链接已失效），文件头不是 zip 就当失败处理，
        // 免得存成一条 0MB、读不出任何信息的假应用。
        if !LocalSigner.isIPAZip(dest) {
            try? fm.removeItem(at: dest)
            throw NSError(domain: "yxq", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "下载到的不是 IPA 文件：软件源链接可能已失效或返回了网页，请在电脑上确认该地址能直接下载 .ipa"
            ])
        }
        let info = LocalSigner.inspectIPA(dest)
        let finalName = info.name.isEmpty ? name : info.name
        let finalBid = info.bundleId.isEmpty ? bundleId : info.bundleId
        let finalVer = info.version.isEmpty ? version : info.version
        let finalIcon = icon.isEmpty ? (info.iconPath ?? "") : icon
        // 图标另存一份到「文件 → 应用图标」，按应用名命名，方便单独查看 / 导出
        if !finalIcon.isEmpty {
            _ = AppIconLibrary.save(name: finalName, fromPath: finalIcon)
        }
        let attrs = try? fm.attributesOfItem(atPath: dest.path)
        let actualSize = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        // 磁盘上的真实大小优先：软件源给的 size 可能为 0 或不准
        let finalSize = actualSize > 0 ? actualSize : size
        let app = PendingApp(id: UUID().uuidString, name: finalName, bundleId: finalBid,
                             version: finalVer, size: finalSize, icon: finalIcon,
                             fileName: fileName, addedAt: nowText(), origin: origin,
                             exeName: info.exe.isEmpty ? nil : info.exe,
                             minOS: info.minOS.isEmpty ? nil : info.minOS,
                             iconPath: info.iconPath)
        items.insert(app, at: 0)
        persist()

        // 导入 / 下载完就在后台解包成工作区，点签名时直接复用，不再现场解压
        let wsURL = dest
        let wsName = finalName
        Task.detached(priority: .utility) {
            if WorkspaceCache.prepare(wsURL) {
                InstallLog.shared.add("已解包到工作区：\(wsName)")
            }
        }
    }

    /// 从软件源下载 ipa 再入队（同时登记到「下载任务」面板，支持进度 / 暂停 / 继续 / 后台）
    func download(from urlString: String, name: String, bundleId: String, version: String, size: Int, icon: String, onStart: ((String) -> Void)? = nil) async throws {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "yxq", code: 1, userInfo: [NSLocalizedDescriptionKey: "下载地址无效"])
        }
        let tmp = try await DownloadCenter.shared.download(url: url, name: name, icon: icon, onStart: onStart)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try add(fileURL: tmp, name: name, bundleId: bundleId, version: version, size: size, icon: icon, origin: "download")
    }

    func remove(_ app: PendingApp) {
        WorkspaceCache.clear(url(for: app))
        try? FileManager.default.removeItem(at: url(for: app))
        items.removeAll { $0.id == app.id }
        persist()
    }

    /// 用磁盘上的真实文件校正大小（软件源给的 size 可能是 0 / 不准），顺手补缺失的包信息。
    /// 很轻：只读文件属性；只有缺名称/包名/图标时才去解 Info.plist。
    func refreshSizesFromDisk() async {
        var changed = false
        for app in items {
            let fileURL = url(for: app)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                  let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 1024 else { continue }
            guard let idx = items.firstIndex(where: { $0.id == app.id }) else { continue }
            if items[idx].size != bytes {
                items[idx].size = bytes
                changed = true
            }
            let needInfo = items[idx].bundleId.isEmpty
                || items[idx].iconPath == nil
                || items[idx].version.isEmpty || items[idx].version == "1.0"
            if needInfo {
                let info = await Task.detached(priority: .utility) { LocalSigner.inspectIPA(fileURL) }.value
                if !info.name.isEmpty { items[idx].name = info.name }
                if !info.bundleId.isEmpty { items[idx].bundleId = info.bundleId }
                if !info.version.isEmpty { items[idx].version = info.version }
                if let icon = info.iconPath {
                    items[idx].iconPath = icon
                    if items[idx].icon.isEmpty { items[idx].icon = icon }
                }
                if !info.exe.isEmpty { items[idx].exeName = info.exe }
                if !info.minOS.isEmpty { items[idx].minOS = info.minOS }
                changed = true
            }
        }
        if changed { persist() }
    }

    /// 给旧版本导入、还没名称/图标的条目补一次元信息
    func enrichMissing() async {
        for app in items where app.iconPath == nil || app.bundleId.isEmpty || app.size <= 0 {
            let fileURL = url(for: app)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let info = await Task.detached(priority: .utility) { LocalSigner.inspectIPA(fileURL) }.value
            guard let idx = items.firstIndex(where: { $0.id == app.id }) else { continue }
            if items[idx].size <= 0,
               let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
               let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 0 {
                items[idx].size = bytes
            }
            if !info.name.isEmpty { items[idx].name = info.name }
            if !info.bundleId.isEmpty { items[idx].bundleId = info.bundleId }
            if !info.version.isEmpty { items[idx].version = info.version }
            if let icon = info.iconPath { items[idx].iconPath = icon; if items[idx].icon.isEmpty { items[idx].icon = icon } }
            if !info.exe.isEmpty { items[idx].exeName = info.exe }
            if !info.minOS.isEmpty { items[idx].minOS = info.minOS }
            persist()
        }
    }

    /// 从回收站恢复一条记录（文件已由 TrashStore 搬回 Pending 目录）
    func restore(_ app: PendingApp) {
        if !items.contains(where: { $0.id == app.id }) {
            items.insert(app, at: 0)
            persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 插件（本地）

@MainActor
final class PluginStore: ObservableObject {
    static let shared = PluginStore()

    private let key = "yxq.plugins"
    @Published var items: [PluginFile] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([PluginFile].self, from: data) {
            items = saved
        }
        persist()
    }

    var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @discardableResult
    func add(fileURL: URL) throws -> PluginFile {
        // 从系统文件选择器拿到的 URL 需要先申请安全作用域
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        let ext = fileURL.pathExtension.lowercased()
        // 保留插件原来的文件名，别用 UUID 盖掉（签名时按文件名注入，名字变了就认不出）
        var fileName = fileURL.lastPathComponent
        if fileName.isEmpty { fileName = "plugin.\(ext.isEmpty ? "dylib" : ext)" }
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(fileName).path) {
            let base = (fileName as NSString).deletingPathExtension
            let e = (fileName as NSString).pathExtension
            var i = 2
            while FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(base)-\(i).\(e)").path) {
                i += 1
            }
            fileName = "\(base)-\(i).\(e)"
        }
        let dest = dir.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: fileURL, to: dest)
        // 导入即校验：空文件 / 网页 / 接口返回直接退回，别等到签名时才报「不是有效的 Mach-O」。
        // zip / deb 允许留下，签名时会自动解包取里面的 dylib。
        switch PluginMaterialize.kind(of: dest) {
        case .empty:
            try? FileManager.default.removeItem(at: dest)
            throw NSError(domain: "yxq", code: 4, userInfo: [NSLocalizedDescriptionKey: "这个文件是空的，导入失败"])
        case .unknown(let why):
            try? FileManager.default.removeItem(at: dest)
            throw NSError(domain: "yxq", code: 5, userInfo: [NSLocalizedDescriptionKey: "导入失败：\(why)"])
        default:
            break
        }
        // size 属性是 NSNumber，直接 as? Int 在部分系统上桥接不到，会记成 0
        let size = ((try? FileManager.default.attributesOfItem(atPath: dest.path))?[.size] as? NSNumber)?.intValue ?? 0
        let item = PluginFile(id: UUID().uuidString, name: fileName,
                              fileName: fileName, size: size, addedAt: nowText())
        items.insert(item, at: 0)
        persist()
        return item
    }

    func remove(_ p: PluginFile) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(p.fileName))
        items.removeAll { $0.id == p.id }
        persist()
    }

    /// 从回收站恢复
    func restore(_ p: PluginFile) {
        if !items.contains(where: { $0.id == p.id }) {
            items.insert(p, at: 0)
            persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
