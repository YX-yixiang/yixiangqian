//
//  HomeView.swift
//  艺祥签
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers
import MapKit
import CoreLocation

struct HomeView: View {
    @EnvironmentObject private var state: AppState
    @State private var detailApp: AppItem?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    summaryCard
                    SearchField(text: $state.keyword)
                        .onSubmit { Task { await state.refreshApps() } }
                    categoryStrip

                    if state.isLoadingApps && state.apps.isEmpty {
                        ProgressView().tint(Brand.cyan).frame(maxWidth: .infinity, minHeight: 200)
                    } else if state.apps.isEmpty {
                        EmptyStateView(icon: "square.grid.2x2",
                                       title: "应用库还是空的",
                                       subtitle: "登录宝塔后台 → 应用库 → 上传 IPA 上架，这里就会出现")
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(state.apps) { app in
                                Button { detailApp = app } label: {
                                    AppCard(app: app)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .yxqHideNavigationBar()
            .refreshable { await state.refreshAll() }
            .sheet(item: $detailApp) { app in
                AppDetailView(app: app)
                    .environmentObject(state)
            }
            .task {
                if state.apps.isEmpty { await state.refreshApps() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandIcon(size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.config?.appName ?? "艺祥签")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Brand.textPrimary)
                Text("艺祥定制 YXDZ · iOS 签名分发")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }
            Spacer()
            if let user = state.user {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("剩余次数")
                        .font(.system(size: 10))
                        .foregroundColor(Brand.textMuted)
                    Text(quotaText(user.quotaLeft))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor((user.quotaLeft ?? 0) == 0 ? Brand.orange : Brand.cyan)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.cardLight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Brand.stroke, lineWidth: 1)
                        )
                )
            }
        }
    }

    private var summaryCard: some View {
        HStack(spacing: 0) {
            summaryItem(title: "应用", value: "\(state.apps.count)", icon: "square.stack.3d.up.fill")
            divider
            summaryItem(title: "证书", value: "\(state.certs.count)", icon: "checkmark.seal.fill")
            divider
            summaryItem(title: "已签名", value: "\(state.tasks.filter { $0.status == "success" }.count)", icon: "checkmark.circle.fill")
        }
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(colors: [Color(hex: 0x1A2A48), Color(hex: 0x121C2E)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    private func summaryItem(title: String, value: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(Brand.cyan.opacity(0.85))
            Text(value)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundColor(Brand.textPrimary)
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Brand.textMuted)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(Brand.stroke)
            .frame(width: 1, height: 34)
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip("全部")
                ForEach(state.categories) { c in
                    categoryChip(c.name)
                }
            }
        }
    }

    private func categoryChip(_ name: String) -> some View {
        let active = state.selectedCategory == name
        return Button {
            state.selectedCategory = name
            Task { await state.refreshApps() }
        } label: {
            Text(name)
                .font(.system(size: 13, weight: active ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(active ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.cardLight))
                )
                .foregroundColor(active ? .white : Brand.textSecond)
                .overlay(
                    Capsule().stroke(active ? Color.clear : Brand.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 应用卡片

struct AppCard: View {
    let app: AppItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                AppIconBadge(urlString: app.icon, size: 52)
                Spacer()
                if (app.requiresSign ?? 1) == 1 {
                    TagView(text: "需签名", color: Brand.cyan)
                } else {
                    TagView(text: "直装", color: Brand.green)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                Text("v\(app.version ?? "1.0") · \(app.sizeText ?? "")")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }
}

// MARK: - 工具页

@MainActor
struct ToolsView: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var state: AppState

    @State private var active: ToolItem?
    @State private var showOnlineSign = false
    @State private var showLocation = false

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        AppNavigation {
            VStack(spacing: 0) {
                Text("工具")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 12)

                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(ToolsView.tools) { t in
                            Button { tap(t) } label: {
                                VStack(spacing: 8) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .fill(t.color.opacity(0.16))
                                            .frame(width: 64, height: 64)
                                        Image(systemName: t.icon)
                                            .font(.system(size: 26, weight: .semibold))
                                            .foregroundColor(t.color)
                                    }
                                    Text(t.title)
                                        .font(.system(size: 12.5))
                                        .foregroundColor(Brand.textPrimary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(item: $active) { t in
                ToolSheet(tool: t)
                    .environmentObject(state)
            }
            .fullScreenCover(isPresented: $showOnlineSign) {
                OnlineSignView()
                    .environmentObject(state)
            }
            .fullScreenCover(isPresented: $showLocation) {
                LocationToolView()
            }
            .task {
                if state.notices.isEmpty { await state.refreshNotices() }
                if state.certs.isEmpty { await state.refreshCerts() }
            }
        }
    }

    private func tap(_ t: ToolItem) {
        switch t.kind {
        case .udid:
            let udid = state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
            if !udid.isEmpty {
                active = t
                return
            }
            guard state.isRegistered else {
                state.requestAuth(reason: "获取本机 UDID 前必须先注册账号", action: "udid")
                return
            }
            if let url = UdidFetcher.shared.beginFetch() {
                UIApplication.shared.open(url)
            } else {
                state.showToast(.init(text: "本地服务启动失败，请重试", isError: true))
            }
        case .source:
            if let url = URL(string: RepoSourceStore.shared.active.url) {
                UIApplication.shared.open(url)
            }
        case .shell:
            state.showToast(.init(text: "应用砸壳还在开发中，敬请期待", isError: false))
        case .plugin:
            active = t
        case .onlineSign:
            showOnlineSign = true
        case .location:
            showLocation = true
        default:
            active = t
        }
    }

    // MARK: 工具定义

    static let tools: [ToolItem] = [
        ToolItem(title: "激活管理", icon: "key.icloud.fill", color: Color(hex: 0xF2C14E), kind: .activation),
        ToolItem(title: "资讯信息", icon: "doc.text.image.fill", color: Color(hex: 0xFF8A4C), kind: .news),
        ToolItem(title: "UDID 检测", icon: "number.circle.fill", color: Color(hex: 0x2F6BFF), kind: .udid),
        ToolItem(title: "系统信息", icon: "info.circle.fill", color: Color(hex: 0xB05CF0), kind: .system),
        ToolItem(title: "证书检测", icon: "checkmark.shield.fill", color: Color(hex: 0x3DDC97), kind: .cert),
        ToolItem(title: "修改 P12 密码", icon: "key.fill", color: Color(hex: 0xF6A03C), kind: .p12Password),
        ToolItem(title: "P12 签名 MobileConfig", icon: "hand.point.up.left.fill", color: Color(hex: 0xC86BF0), kind: .p12Config),
        ToolItem(title: "SSL 签名 MobileConfig", icon: "lock.shield.fill", color: Color(hex: 0x37D4E0), kind: .sslConfig),
        ToolItem(title: "WebDAV", icon: "cloud.fill", color: Color(hex: 0x14B8C4), kind: .webdav),
        ToolItem(title: "开发者", icon: "hammer.fill", color: Color(hex: 0xE8574A), kind: .developer),
        ToolItem(title: "插件库", icon: "square.grid.2x2.fill", color: Color(hex: 0x3D8BFD), kind: .plugin),
        ToolItem(title: "定位工具", icon: "location.fill", color: Color(hex: 0x4C8DFF), kind: .location),
        ToolItem(title: "应用砸壳", icon: "shippingbox.fill", color: Color(hex: 0x34C759), kind: .shell),
        ToolItem(title: "发卡商城（开发中）", icon: "cart.fill", color: Color(hex: 0xF7913C), kind: .cardShop),
    ]
}

struct ToolItem: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let color: Color
    let kind: ToolKind
}

enum ToolKind {
    case activation, news, udid, system, cert, p12Password, p12Config, sslConfig
    case webdav, developer, source, shell, plugin, onlineSign, cardShop, account, location
}

// MARK: - 工具详情

@MainActor
struct ToolSheet: View {
    @EnvironmentObject private var state: AppState
    let tool: ToolItem
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var udidFetcher = UdidFetcher.shared
    @ObservedObject private var localCerts = LocalCertStore.shared
    @State private var deviceLookup: DeviceLookupPayload?

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    content
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
            .task(id: state.currentUdid) {
                guard case .system = tool.kind else { return }
                await loadDeviceLookup()
            }
        }
    }

    private var effectiveUdid: String {
        state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var modelValue: String {
        let local = DeviceInfo.modelName
        if !local.isEmpty, local != "iPhone", local != "iPad", !local.contains(",") {
            return local
        }
        if let model = deviceLookup?.model, !model.isEmpty {
            return DeviceInfo.modelName(for: model)
        }
        return local.isEmpty || local == "iPhone" || local == "iPad" ? "未知机型" : local
    }

    private var identifierValue: String {
        let hardware = DeviceInfo.hardware
        if hardware.contains(",") { return hardware }
        if let product = deviceLookup?.product, !product.isEmpty { return product }
        return hardware.isEmpty || hardware == "iPhone" || hardware == "iPad" ? "—" : hardware
    }

    private var serialValue: String? {
        guard !effectiveUdid.isEmpty else { return nil }
        let local = DeviceInfo.serialNumber
        if !local.isEmpty, local != "—" { return local }
        if let serial = deviceLookup?.serial, !serial.isEmpty { return serial }
        return "—"
    }

    private func loadDeviceLookup() async {
        let udid = effectiveUdid
        guard !udid.isEmpty else {
            deviceLookup = nil
            return
        }
        do {
            let payload: DeviceLookupPayload = try await APIClient.shared.get(
                "/api/v1/device/lookup", query: ["udid": udid]
            )
            if payload.found == true {
                deviceLookup = payload
            }
        } catch {
            // 本地信息仍然可以展示，不因为远端查询失败而影响页面
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tool.kind {
        case .activation, .account:
            VStack(alignment: .leading, spacing: 10) {
                InfoRow(label: "昵称", value: state.user?.nickname ?? "—")
                InfoRow(label: "剩余次数", value: quotaText(state.user?.quotaLeft))
                InfoRow(label: "已用次数", value: "\(state.user?.quotaUsed ?? 0) 次")
                InfoRow(label: "会员到期", value: state.user?.vipExpireAt ?? "—")
                InfoRow(label: "试用到期", value: state.user?.trialExpireAt ?? "—")
                InfoRow(label: "设备", value: state.user?.udid ?? "未获取", mono: true)
                InfoRow(label: "服务器", value: AppEnv.apiBaseURL.absoluteString, mono: true)
            }
            .brandCard()

        case .system:
            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    sectionTitle("UDID 信息")
                    InfoRow(label: "UDID", value: effectiveUdid.isEmpty ? "未获取" : effectiveUdid, mono: true)
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("设备信息")
                    InfoRow(label: "设备型号", value: modelValue)
                    InfoRow(label: "设备标识", value: identifierValue, mono: true)
                    InfoRow(label: "设备名称", value: DeviceInfo.deviceName)
                    InfoRow(label: "系统名称", value: DeviceInfo.systemName)
                    InfoRow(label: "系统版本", value: DeviceInfo.systemVersion)
                    InfoRow(label: "设备类型", value: DeviceInfo.deviceType)
                    if let serial = serialValue {
                        InfoRow(label: "序列号", value: serial, mono: true)
                    }
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("硬件信息")
                    InfoRow(label: "处理器架构", value: DeviceInfo.processorArchitecture, mono: true)
                    InfoRow(label: "总内存", value: DeviceInfo.memory)
                    InfoRow(label: "存储空间", value: DeviceInfo.disk)
                    InfoRow(label: "CPU 核心数", value: DeviceInfo.cpuCores)
                    InfoRow(label: "电池", value: DeviceInfo.battery)
                    InfoRow(label: "Wi-Fi 地址", value: DeviceInfo.wifiAddress, mono: true)
                    InfoRow(label: "蓝牙地址", value: DeviceInfo.bluetoothAddress, mono: true)
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("屏幕信息")
                    InfoRow(label: "屏幕分辨率", value: DeviceInfo.screenResolution, mono: true)
                    InfoRow(label: "缩放比例", value: DeviceInfo.screenScale)
                    InfoRow(label: "亮度", value: DeviceInfo.brightness)
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("应用信息")
                    InfoRow(label: "应用名称", value: DeviceInfo.appName)
                    InfoRow(label: "应用版本", value: AppEnv.appVersion)
                    InfoRow(label: "Build", value: AppEnv.appBuild)
                    InfoRow(label: "Bundle ID", value: DeviceInfo.bundleId, mono: true)
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("安全信息")
                    InfoRow(label: "越狱状态", value: DeviceInfo.jailbreakStatus)
                    InfoRow(label: "密码锁定", value: DeviceInfo.passcodeStatus)
                    InfoRow(label: "屏幕锁定", value: DeviceInfo.screenLockStatus)
                }
                .brandCard()

                VStack(spacing: 10) {
                    sectionTitle("其他")
                    InfoRow(label: "IDFV", value: DeviceInfo.idfv, mono: true)
                    InfoRow(label: "语言 / 时区", value: "\(DeviceInfo.language) · \(DeviceInfo.timeZone)")
                    InfoRow(label: "开机时间", value: DeviceInfo.bootTime)
                    InfoRow(label: "离线模式", value: state.isOffline ? "是" : "否")
                }
                .brandCard()
            }

        case .news:
            if state.notices.isEmpty {
                EmptyStateView(icon: "doc.text", title: "暂无公告", subtitle: "后台发布公告后会显示在这里")
            } else {
                ForEach(state.notices) { n in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(n.title).font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.textPrimary)
                        Text(n.content ?? "").font(.system(size: 12)).foregroundColor(Brand.textSecond).lineSpacing(3)
                        Text(shortDate(n.createdAt)).font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .brandCard(padding: 14)
                }
            }

        case .cert:
            if localCerts.items.isEmpty {
                VStack(spacing: 10) {
                    EmptyStateView(icon: "checkmark.seal", title: "本机还没有证书",
                                   subtitle: "到「文件 → 导入的证书」里导入 .p12 和 .mobileprovision")
                    Text("这里检测的是这台手机上已经导入的证书，不上传、不读取服务器。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .multilineTextAlignment(.center)
                }
                .brandCard(padding: 16)
            } else {
                ForEach(localCerts.items) { c in
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: c.hasProfile ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(c.hasProfile ? Brand.green : Brand.orange)
                            Text(c.name).font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.textPrimary)
                            Spacer()
                            TagView(text: certStatus(c), color: certStatusColor(c))
                        }
                        InfoRow(label: "Bundle ID", value: c.bundleId.isEmpty ? "未读到" : c.bundleId, mono: true)
                        InfoRow(label: "Team ID", value: c.teamId.isEmpty ? "—" : c.teamId, mono: true)
                        InfoRow(label: "到期时间", value: c.expireAt.isEmpty ? "—" : c.expireAt)
                        InfoRow(label: "设备白名单", value: c.deviceCount == 0 ? "不限设备（企业证书）" : "\(c.deviceCount) 台")
                        InfoRow(label: "p12 文件", value: c.hasP12 ? "已导入" : "缺失")
                        InfoRow(label: "描述文件", value: c.hasProfile ? "已导入" : "缺失（需补描述文件）")
                    }
                    .brandCard(padding: 14)
                }
                Text("检测范围：本机已导入的证书文件（沙盒 Certs 目录），不请求服务器。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.textMuted)
            }

        case .developer:
            VStack(alignment: .leading, spacing: 10) {
                InfoRow(label: "Bundle ID", value: "com.yxqsign.app", mono: true)
                InfoRow(label: "API 域名", value: AppEnv.apiBaseURL.absoluteString, mono: true)
                InfoRow(label: "默认源", value: RepoSourceStore.shared.active.url, mono: true)
                InfoRow(label: "签名方式", value: "服务端 zsign（离线仅浏览）")
                InfoRow(label: "构建通道", value: "GitHub Actions · macos-latest")
            }
            .brandCard()

        case .shell:
            VStack(alignment: .leading, spacing: 10) {
                Text("功能开发中")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text("应用砸壳还在开发中，后续会支持从已安装的 App 提取可执行文件并生成 IPA。")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(3)
                Text("敬请期待")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
            }
            .brandCard(padding: 16)

        case .plugin:
            PluginLibraryView()

        case .onlineSign:
            Text("在线签名请到「应用」页：未签名列表里选一个应用 → 点「签名」→ 选证书。")
                .font(.system(size: 12.5)).foregroundColor(Brand.textSecond).lineSpacing(3)
                .brandCard()

        case .udid:
            UdidToolView()

        case .source:
            VStack(alignment: .leading, spacing: 8) {
                InfoRow(label: "当前源", value: RepoSourceStore.shared.active.url, mono: true)
                Text("点击图标会直接用浏览器打开当前软件源地址。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.textMuted)
            }
            .brandCard()

        case .p12Password:
            P12PasswordToolView()

        case .p12Config, .sslConfig, .webdav, .cardShop:
            Text(placeholderText)
                .font(.system(size: 12.5)).foregroundColor(Brand.textSecond).lineSpacing(3)
                .brandCard()
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        HStack {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.textSecond)
            Spacer()
        }
    }

    private func certStatus(_ c: LocalCert) -> String {
        if !c.hasProfile { return "缺描述文件" }
        if !c.hasP12 { return "缺 p12" }
        if isCertExpired(c.expireAt) { return "已过期" }
        return "可用"
    }

    private func certStatusColor(_ c: LocalCert) -> Color {
        certStatus(c) == "可用" ? Brand.green : (certStatus(c) == "已过期" ? Brand.red : Brand.orange)
    }

    private func isCertExpired(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        guard let d = df.date(from: String(text.prefix(10))) else { return false }
        return d < Date()
    }

    private var placeholderText: String {
        switch tool.kind {
        case .cardShop:
            return "发卡商城开发中：后续接卡密自动发货、订单查询。"
        default:
            return "该工具正在开发，暂未开放。已上线功能：软件源、应用签名、证书、UDID、插件与公告。"
        }
    }
}

// MARK: - 插件库（后台外链同步）

@MainActor
struct PluginLibraryView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var downloader = PluginDownloader.shared
    @State private var category = "微信插件"
    @State private var items: [PluginLibraryItem] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var didLoad = false

    private let categories = ["微信插件", "其他插件"]

    private var filtered: [PluginLibraryItem] {
        items.filter { $0.category == category }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("插件库")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                    Text("插件由后台「插件库」同步，点「下载」直接存进 App，装好的会出现在「文件 → 插件」里。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(2)
                }
                Spacer()
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.cyan)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Brand.cardLight))
                }
                .buttonStyle(.plain)
                .disabled(loading)
            }

            HStack(spacing: 10) {
                ForEach(categories, id: \.self) { c in
                    Button {
                        category = c
                    } label: {
                        Text(c)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(category == c ? .white : Brand.textSecond)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(category == c ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.cardLight))
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            if loading {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("正在同步插件…")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textSecond)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 28)
            } else if let errorText {
                VStack(spacing: 10) {
                    Text(errorText)
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textSecond)
                        .multilineTextAlignment(.center)
                    Button("重新加载") { Task { await load() } }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Brand.cyan)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if filtered.isEmpty {
                EmptyStateView(icon: "puzzlepiece.extension", title: "暂无\(category)",
                               subtitle: "后台插件库添加并上架后会同步到这里")
                    .padding(.vertical, 18)
            } else {
                ForEach(filtered) { item in
                    pluginCard(item)
                }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            await load()
        }
    }

    private func pluginCard(_ item: PluginLibraryItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                        .lineLimit(1)
                    TagView(text: item.category, color: item.category == "微信插件" ? Brand.green : Brand.cyan)
                }
                if let err = downloader.failures[item.id] {
                    Text(err)
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.red)
                        .lineLimit(2)
                } else {
                    Text(pluginSubtitle(item))
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            pluginTrailing(item)
        }
        .brandCard(padding: 12)
    }

    private func pluginSubtitle(_ item: PluginLibraryItem) -> String {
        if downloader.downloadedFile(item.id) != nil {
            return "已下载 · \(Self.sizeText(downloader.downloadedSize(item.id))) · 可在「文件」页查看"
        }
        let desc = item.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty { return desc }
        if item.remoteSize > 0 { return Self.sizeText(item.remoteSize) }
        return "点右侧按钮下载到 App"
    }

    @ViewBuilder
    private func pluginTrailing(_ item: PluginLibraryItem) -> some View {
        if let p = downloader.progress[item.id] {
            HStack(spacing: 7) {
                ProgressView(value: min(max(p, 0), 1))
                    .progressViewStyle(.circular)
                    .scaleEffect(0.8)
                    .tint(Brand.cyan)
                Text(p > 0.01 ? "\(Int(p * 100))%" : "取件中")
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
                    .frame(minWidth: 34, alignment: .leading)
                Button {
                    downloader.cancel(item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(Brand.textMuted)
                }
                .buttonStyle(.plain)
            }
        } else if downloader.downloadedFile(item.id) != nil {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(Brand.green)
                Button {
                    downloader.remove(item.id)
                } label: {
                    Text("删除")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                }
                .buttonStyle(.plain)
            }
        } else {
            Button {
                downloader.start(item)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text("下载")
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(Brand.cyan)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Brand.cyan.opacity(0.16)))
            }
            .buttonStyle(.plain)
        }
    }

    static func sizeText(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "大小未知" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            let payload: PluginLibraryPayload = try await APIClient.shared.get("/api/v1/plugins")
            items = payload.items ?? []
        } catch {
            errorText = "同步失败：\(error.localizedDescription)"
        }
        loading = false
    }
}

// MARK: - UDID 检测（输入 / 查询 / 设备信息）

private struct UdidInfoLine: Identifiable {
    let id = UUID()
    let icon: String
    let label: String
    let value: String
    let mono: Bool

    init(_ icon: String, _ label: String, _ value: String, mono: Bool = false) {
        self.icon = icon
        self.label = label
        self.value = value
        self.mono = mono
    }
}

private struct UdidQueryResult {
    let udid: String
    let sections: [(String, [UdidInfoLine])]
    let note: String?
}

private struct DeviceLookupPayload: Decodable {
    let ok: Bool?
    let found: Bool?
    let model: String?
    let system: String?
    let serial: String?
    let product: String?
}

private struct UdidToolView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var fetcher = UdidFetcher.shared

    @State private var input = ""
    @State private var result: UdidQueryResult?
    @State private var querying = false
    @State private var queried = false

    private var effectiveUdid: String {
        state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "number")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Brand.textMuted)
                TextField("输入 UDID，例如 00008140-0018385E0C7B001C", text: $input)
                    .font(.system(size: 14))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Brand.card)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Brand.stroke, lineWidth: 0.6))

            Button {
                query()
            } label: {
                HStack(spacing: 6) {
                    if querying { ProgressView().tint(.white) }
                    Text(querying ? "查询中…" : "查询")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .foregroundColor(.white)
                .background(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Brand.textMuted : Brand.accent)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || querying)

            if effectiveUdid.isEmpty {
                Button {
                    openFetchPage()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle")
                        Text("还没有 UDID？点此获取本机 UDID")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Brand.accent)
                }
                .padding(.top, -2)
            }

            if let result {
                VStack(alignment: .leading, spacing: 8) {
                    Text("设备信息")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.textMuted)
                        .padding(.leading, 4)

                    ForEach(Array(result.sections.enumerated()), id: \.offset) { _, section in
                        VStack(spacing: 0) {
                            ForEach(Array(section.1.enumerated()), id: \.element.id) { index, line in
                                infoRow(line)
                                if index < section.1.count - 1 {
                                    Divider().padding(.leading, 42)
                                }
                            }
                        }
                        .background(Brand.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 0.6))
                    }

                    if let note = result.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(2)
                            .padding(.horizontal, 4)
                    }

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = result.udid
                            state.showToast(.init(text: "UDID 已复制", isError: false))
                        } label: {
                            Label("复制 UDID", systemImage: "doc.on.doc")
                                .font(.system(size: 12.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .foregroundColor(Brand.accent)
                                .background(Brand.cardLight)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }

                        Button {
                            openFetchPage()
                        } label: {
                            Label("重新获取", systemImage: "arrow.clockwise")
                                .font(.system(size: 12.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .foregroundColor(Brand.textSecond)
                                .background(Brand.cardLight)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                    .padding(.top, 2)
                }
            } else if queried {
                EmptyStateView(icon: "questionmark.circle", title: "没有查到这台设备",
                               subtitle: "确认 UDID 完整；本机 UDID 可以显示最完整的硬件信息")
                    .brandCard(padding: 16)
            } else if !effectiveUdid.isEmpty {
                Text("已自动填入本机 UDID，点「查询」查看机型、序列号等完整信息。")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textMuted)
            } else {
                Text("UDID 是设备的唯一标识。安装描述文件后回到 App 会自动填入，点「查询」即可看到设备型号、序列号、系统版本、存储、电池等信息。")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(2)
            }
        }
        .onAppear {
            if input.isEmpty, !effectiveUdid.isEmpty {
                input = effectiveUdid
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .yxqUdidUpdated)) { _ in
            guard !effectiveUdid.isEmpty else { return }
            input = effectiveUdid
            if queried { query() }
        }
    }

    private func infoRow(_ line: UdidInfoLine) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: line.icon)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Brand.textSecond)
                .frame(width: 20, alignment: .center)
                .padding(.top, 1)
            Text(line.label)
                .font(.system(size: 13))
                .foregroundColor(Brand.textPrimary)
            Spacer(minLength: 12)
            Text(line.value)
                .font(line.mono ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
                .foregroundColor(Brand.textSecond)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func query() {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard value.range(of: #"^[0-9A-F-]{8,64}$"#, options: .regularExpression) != nil else {
            state.showToast(.init(text: "UDID 格式不对，应为 8-64 位字母数字或短横线", isError: true))
            return
        }
        querying = true
        queried = true

        if value == effectiveUdid.uppercased() {
            result = localResult(for: value)
            querying = false
            return
        }

        Task {
            defer { querying = false }
            do {
                let payload: DeviceLookupPayload = try await APIClient.shared.get(
                    "/api/v1/device/lookup", query: ["udid": value]
                )
                if payload.found == true {
                    result = remoteResult(for: value, payload: payload)
                } else {
                    result = UdidQueryResult(
                        udid: value,
                        sections: [("查询结果", [
                            UdidInfoLine("display", "平台", "ios"),
                            UdidInfoLine("number", "UDID", value, mono: true),
                            UdidInfoLine("questionmark.circle", "状态", "未收录")
                        ])],
                        note: "这个 UDID 还没有在本平台登记过，只能查到平台类型。查询本机 UDID 才能显示机型、序列号、存储、电池等完整信息。"
                    )
                }
            } catch {
                result = UdidQueryResult(
                    udid: value,
                    sections: [("查询结果", [
                        UdidInfoLine("display", "平台", "ios"),
                        UdidInfoLine("number", "UDID", value, mono: true),
                        UdidInfoLine("wifi.exclamationmark", "状态", "服务端查询失败")
                    ])],
                    note: "网络或服务端异常，稍后重试；本机 UDID 不依赖服务端，可以直接查询。"
                )
            }
        }
    }

    private func localResult(for value: String) -> UdidQueryResult {
        let basic = [
            UdidInfoLine("display", "平台", "ios"),
            UdidInfoLine("iphone", "类型", DeviceInfo.deviceType.lowercased()),
            UdidInfoLine("laptopcomputer", "型号", DeviceInfo.modelName),
            UdidInfoLine("number", "序列号", DeviceInfo.serialNumber, mono: true),
            UdidInfoLine("cpu", "机型标识", DeviceInfo.hardware, mono: true),
            UdidInfoLine("gear", "系统版本", DeviceInfo.system)
        ]
        let hardware = [
            UdidInfoLine("cpu", "处理器", DeviceInfo.cpu),
            UdidInfoLine("memorychip", "运行内存", DeviceInfo.memory),
            UdidInfoLine("internaldrive", "存储", DeviceInfo.disk),
            UdidInfoLine("rectangle.inset.filled", "屏幕", DeviceInfo.screen),
            UdidInfoLine("battery.75percent", "电池", DeviceInfo.battery),
            UdidInfoLine("wifi", "Wi-Fi 地址", DeviceInfo.wifiAddress, mono: true),
            UdidInfoLine("antenna.radiowaves.left.and.right", "蓝牙地址", DeviceInfo.bluetoothAddress, mono: true),
            UdidInfoLine("simcard", "IMEI", DeviceInfo.imei, mono: true),
            UdidInfoLine("simcard.2", "MEID", DeviceInfo.meid, mono: true)
        ]
        let identity = [
            UdidInfoLine("number", "UDID", value, mono: true),
            UdidInfoLine("checkmark.seal", "ECID", DeviceInfo.ecid, mono: true),
            UdidInfoLine("app.badge", "IDFV", DeviceInfo.idfv, mono: true),
            UdidInfoLine("globe", "销售地区", DeviceInfo.regionInfo, mono: true),
            UdidInfoLine("paintpalette", "设备颜色", DeviceInfo.deviceColor),
            UdidInfoLine("character.bubble", "语言 / 时区", "\(DeviceInfo.language) · \(DeviceInfo.timeZone)"),
            UdidInfoLine("clock", "开机时间", DeviceInfo.bootTime),
            UdidInfoLine("app", "App 版本", "\(AppEnv.appVersion) (\(AppEnv.appBuild))")
        ]
        return UdidQueryResult(
            udid: value,
            sections: [("基本信息", basic), ("硬件与网络", hardware), ("设备标识", identity)],
            note: "以上为本机实时读取；序列号、Wi-Fi/蓝牙地址来自系统设备信息接口，换机或刷机会变化。"
        )
    }

    private func remoteResult(for value: String, payload: DeviceLookupPayload) -> UdidQueryResult {
        let hardware = payload.model ?? ""
        let marketing = hardware.isEmpty ? "—" : DeviceInfo.modelName(for: hardware)
        let type = hardware.lowercased().hasPrefix("ipad") ? "ipad" : "iphone"
        let rows = [
            UdidInfoLine("display", "平台", "ios"),
            UdidInfoLine("iphone", "类型", type),
            UdidInfoLine("laptopcomputer", "型号", marketing),
            UdidInfoLine("number", "序列号", payload.serial ?? "—", mono: true),
            UdidInfoLine("cpu", "机型标识", hardware.isEmpty ? "—" : hardware, mono: true),
            UdidInfoLine("gear", "系统版本", payload.system ?? "—"),
            UdidInfoLine("number", "UDID", value, mono: true)
        ]
        return UdidQueryResult(
            udid: value,
            sections: [("查询结果", rows)],
            note: payload.serial == nil ? "该设备登记时没有上报序列号，所以这里显示 —；在本机查询可以读取序列号。" : nil
        )
    }

    private func openFetchPage() {
        guard state.isRegistered else {
            state.requestAuth(reason: "获取本机 UDID 前必须先注册账号", action: "udid")
            return
        }
        guard let url = fetcher.beginFetch() else {
            state.showToast(.init(text: "无法打开安装页，请检查服务端地址", isError: true))
            return
        }
        UIApplication.shared.open(url)
    }
}

// MARK: - 修改 P12 密码

private struct P12PasswordToolView: View {
    @EnvironmentObject private var state: AppState

    @State private var showImporter = false
    @State private var p12URL: URL?
    @State private var p12Name = "未选择"
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var busy = false
    @State private var exportedURL: URL?
    @State private var showShare = false

    private var p12Type: UTType {
        UTType(filenameExtension: "p12") ?? .data
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("选择本机 .p12 证书，输入原密码和新密码，修改后会导出一个新的 .p12 文件。")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(3)

                Button {
                    showImporter = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Brand.orange)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("P12 证书")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Brand.textPrimary)
                            Text(p12Name)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(Brand.textMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(p12URL == nil ? "选择文件" : "重新选择")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Brand.orange)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.card)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                    )
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    Text("原密码").font(.system(size: 12.5)).foregroundColor(Brand.textSecond)
                    SecureField("当前 p12 密码", text: $oldPassword)
                        .textContentType(.password)
                        .padding(12)
                        .background(fieldBackground)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("新密码").font(.system(size: 12.5)).foregroundColor(Brand.textSecond)
                    SecureField("要设置的新密码", text: $newPassword)
                        .textContentType(.newPassword)
                        .padding(12)
                        .background(fieldBackground)
                }

                PrimaryButton(
                    title: busy ? "正在修改…" : "修改密码并导出",
                    systemImage: "key.fill",
                    enabled: p12URL != nil && !oldPassword.isEmpty && !newPassword.isEmpty && !busy,
                    loading: busy
                ) {
                    changePassword()
                }

                Text("p12 会通过 HTTPS 上传到你自己的服务器处理，处理完立即丢弃，不保存文件。导出后可在分享面板里存到「文件」或发给电脑。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(2)
            }
            .brandCard(padding: 16)

            if let exportedURL {
                HStack(spacing: 10) {
                    Image(systemName: "doc.badge.plus")
                        .foregroundColor(Brand.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已生成新证书")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Brand.textPrimary)
                        Text(exportedURL.lastPathComponent)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Brand.textMuted)
                    }
                    Spacer()
                    Button("分享 / 导出") { showShare = true }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.cyan)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.green.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.green.opacity(0.25), lineWidth: 1))
                )
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [p12Type]) { result in
            handleImport(result)
        }
        .sheet(isPresented: $showShare) {
            if let exportedURL {
                ActivitySheet(items: [exportedURL])
            }
        }
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Brand.cardLight)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent("p12-input-\(UUID().uuidString).p12")
            if FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.removeItem(at: dst)
            }
            try FileManager.default.copyItem(at: url, to: dst)
            p12URL = dst
            p12Name = url.lastPathComponent
            exportedURL = nil
            state.showToast(.init(text: "已选择 \(url.lastPathComponent)", isError: false))
        } catch {
            state.showToast(.init(text: "选择文件失败：\(error.localizedDescription)", isError: true))
        }
    }

    private func changePassword() {
        guard let p12URL else { return }
        guard !oldPassword.isEmpty, !newPassword.isEmpty else { return }
        guard newPassword != oldPassword else {
            state.showToast(.init(text: "新密码不能和原密码相同", isError: true))
            return
        }
        guard state.isRegistered else {
            state.requestAuth(reason: "修改 P12 密码前必须先注册账号", action: "p12Password")
            return
        }

        busy = true
        let old = oldPassword
        let new = newPassword
        Task {
            do {
                let output = try await APIClient.shared.changeP12Password(
                    fileURL: p12URL,
                    oldPassword: old,
                    newPassword: new
                )
                await MainActor.run {
                    busy = false
                    exportedURL = output
                    state.showToast(.init(text: "P12 密码已修改，可以导出新文件了", isError: false))
                }
            } catch {
                await MainActor.run {
                    busy = false
                    state.showToast(.init(text: error.localizedDescription, isError: true))
                }
            }
        }
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}




// MARK: - 插件下载（App 内保存，走服务端中转）

/// 插件文件下载到 App 沙盒，下载完直接登记到「文件 → 插件」里
final class PluginDownloader: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = PluginDownloader()

    /// 0...1，key 是插件 id
    @Published fileprivate(set) var progress: [Int: Double] = [:]
    /// 失败原因
    @Published fileprivate(set) var failures: [Int: String] = [:]
    /// 让卡片在下载完成时重绘
    @Published fileprivate(set) var revision = 0

    private var tasks: [Int: URLSessionDownloadTask] = [:]
    private var pendingNames: [Int: String] = [:]
    /// 插件 id → 「文件 → 插件」里的实际文件名
    private var library: [Int: String] = [:]

    private static let libraryKey = "yxq.plugin.library"

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 1800
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    private override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.libraryKey),
           let map = try? JSONDecoder().decode([Int: String].self, from: data) {
            library = map
        }
    }

    private func persistLibrary() {
        if let data = try? JSONEncoder().encode(library) {
            UserDefaults.standard.set(data, forKey: Self.libraryKey)
        }
    }

    static var directory: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Plugins", isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    func isDownloading(_ id: Int) -> Bool {
        tasks[id] != nil
    }

    /// 下载完成后落地的文件（在「文件 → 插件」目录里）
    func downloadedFile(_ id: Int) -> URL? {
        guard let name = library[id], !name.isEmpty else { return nil }
        let url = Self.directory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func downloadedSize(_ id: Int) -> Int64 {
        guard let url = downloadedFile(id),
              let attr = try? FileManager.default.attributesOfItem(atPath: url.path) else { return 0 }
        return (attr[.size] as? NSNumber)?.int64Value ?? 0
    }

    @MainActor
    func remove(_ id: Int) {
        if let name = library[id],
           let file = PluginStore.shared.items.first(where: { $0.fileName == name }) {
            PluginStore.shared.remove(file)
        }
        library[id] = nil
        persistLibrary()
        failures[id] = nil
        progress[id] = nil
        revision += 1
    }

    func cancel(_ id: Int) {
        tasks[id]?.cancel()
        tasks[id] = nil
        progress[id] = nil
        pendingNames[id] = nil
        revision += 1
    }

    func start(_ item: PluginLibraryItem) {
        guard tasks[item.id] == nil else { return }
        guard var comps = URLComponents(url: AppEnv.apiBaseURL.appendingPathComponent("/api/v1/plugins/file"),
                                       resolvingAgainstBaseURL: false) else {
            failures[item.id] = "服务端地址不合法"
            return
        }
        comps.queryItems = [URLQueryItem(name: "id", value: "\(item.id)")]
        guard let url = comps.url else {
            failures[item.id] = "服务端地址不合法"
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 600
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        var base = item.fileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if base.isEmpty {
            base = "\(item.name).dylib"
        }
        let safe = base.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        pendingNames[item.id] = "\(item.id)_\(safe.isEmpty ? "plugin.dylib" : safe)"

        failures[item.id] = nil
        progress[item.id] = 0
        let task = session.downloadTask(with: req)
        tasks[item.id] = task
        task.resume()
    }

    private func id(for task: URLSessionTask) -> Int? {
        tasks.first(where: { $0.value === task })?.key
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let id = id(for: downloadTask), totalBytesExpectedToWrite > 0 else { return }
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { self.progress[id] = p }
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let id = id(for: downloadTask) else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let finish: () -> Void = { DispatchQueue.main.async { self.tasks[id] = nil } }

        if status != 200 && status != 206 {
            let body = (try? String(contentsOf: location, encoding: .utf8)) ?? ""
            var msg = "服务端返回 HTTP \(status)"
            if let data = body.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let m = obj["msg"] as? String, !m.isEmpty { msg = m }
                else if let m = obj["message"] as? String, !m.isEmpty { msg = m }
            }
            finish()
            DispatchQueue.main.async {
                self.progress[id] = nil
                self.failures[id] = msg
            }
            return
        }

        // 先把临时文件改成插件名，再登记进「文件 → 插件」，这样文件页能直接看到
        var raw = pendingNames[id] ?? "\(id)_plugin.dylib"
        if let rng = raw.range(of: "\(id)_") {
            raw = String(raw[rng.upperBound...])
        }
        let displayName = raw.isEmpty ? "plugin-\(id).dylib" : raw
        let staged = FileManager.default.temporaryDirectory
            .appendingPathComponent("yxq-plugin-\(UUID().uuidString)-\(displayName)")
        do {
            if FileManager.default.fileExists(atPath: staged.path) {
                try? FileManager.default.removeItem(at: staged)
            }
            try FileManager.default.copyItem(at: location, to: staged)
            let size = (try? FileManager.default.attributesOfItem(atPath: staged.path))?[.size] as? NSNumber
            if (size?.int64Value ?? 0) < 64 {
                try? FileManager.default.removeItem(at: staged)
                finish()
                DispatchQueue.main.async {
                    self.progress[id] = nil
                    self.failures[id] = "下载到的文件是空的，请稍后重试"
                }
                return
            }
            finish()
            Task { @MainActor in
                defer { try? FileManager.default.removeItem(at: staged) }
                do {
                    try PluginStore.shared.add(fileURL: staged)
                    if let file = PluginStore.shared.items.first {
                        self.library[id] = file.fileName
                        self.persistLibrary()
                    }
                    self.progress[id] = nil
                    self.failures[id] = nil
                    self.revision += 1
                } catch {
                    self.progress[id] = nil
                    self.failures[id] = "保存失败：\(error.localizedDescription)"
                }
            }
        } catch {
            finish()
            DispatchQueue.main.async {
                self.progress[id] = nil
                self.failures[id] = "保存失败：\(error.localizedDescription)"
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = self.id(for: task) else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        DispatchQueue.main.async {
            self.tasks[id] = nil
            self.progress[id] = nil
            self.failures[id] = "下载失败：\(error.localizedDescription)"
        }
    }
}


// MARK: - 定位工具（坐标 / 收藏 / GPX 轨迹）

struct GeoCoord: Codable, Equatable, Hashable {
    var lat: Double
    var lon: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var text: String { String(format: "%.6f, %.6f", lat, lon) }
}

struct GeoPlace: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var lat: Double
    var lon: Double
    var createdAt: Date = Date()

    var coord: GeoCoord { GeoCoord(lat: lat, lon: lon) }
}

struct GeoRoute: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var points: [GeoCoord]
    var createdAt: Date = Date()
}

/// WGS-84 <-> GCJ-02（高德 / 腾讯用的火星坐标）
enum GeoMath {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func outOfChina(_ lat: Double, _ lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * Double.pi) + 40.0 * sin(y / 3.0 * Double.pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * Double.pi) + 320 * sin(y * Double.pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * Double.pi) + 40.0 * sin(x / 3.0 * Double.pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * Double.pi) + 300.0 * sin(x / 30.0 * Double.pi)) * 2.0 / 3.0
        return ret
    }

    static func wgs2gcj(_ c: GeoCoord) -> GeoCoord {
        if outOfChina(c.lat, c.lon) { return c }
        var dLat = transformLat(c.lon - 105.0, c.lat - 35.0)
        var dLon = transformLon(c.lon - 105.0, c.lat - 35.0)
        let radLat = c.lat / 180.0 * Double.pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * Double.pi)
        dLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * Double.pi)
        return GeoCoord(lat: c.lat + dLat, lon: c.lon + dLon)
    }

    /// 反算：迭代逼近，误差在 1 米内
    static func gcj2wgs(_ c: GeoCoord) -> GeoCoord {
        if outOfChina(c.lat, c.lon) { return c }
        var wgs = c
        for _ in 0..<3 {
            let g = wgs2gcj(wgs)
            wgs.lat -= (g.lat - c.lat)
            wgs.lon -= (g.lon - c.lon)
        }
        return wgs
    }

    static func distance(_ a: GeoCoord, _ b: GeoCoord) -> Double {
        CLLocation(latitude: a.lat, longitude: a.lon)
            .distance(from: CLLocation(latitude: b.lat, longitude: b.lon))
    }
}

final class GeoStore: ObservableObject {
    static let shared = GeoStore()

    @Published var favorites: [GeoPlace] = []
    @Published var routes: [GeoRoute] = []

    private let fKey = "yxq.geo.favorites"
    private let rKey = "yxq.geo.routes"

    private init() { load() }

    func load() {
        if let d = UserDefaults.standard.data(forKey: fKey),
           let v = try? JSONDecoder().decode([GeoPlace].self, from: d) {
            favorites = v
        }
        if let d = UserDefaults.standard.data(forKey: rKey),
           let v = try? JSONDecoder().decode([GeoRoute].self, from: d) {
            routes = v
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(d, forKey: fKey)
        }
        if let d = try? JSONEncoder().encode(routes) {
            UserDefaults.standard.set(d, forKey: rKey)
        }
    }

    func addPlace(_ p: GeoPlace) {
        favorites.insert(p, at: 0)
        persist()
    }

    func removePlace(_ id: String) {
        favorites.removeAll { $0.id == id }
        persist()
    }

    func addRoute(_ r: GeoRoute) {
        routes.insert(r, at: 0)
        persist()
    }

    func removeRoute(_ id: String) {
        routes.removeAll { $0.id == id }
        persist()
    }
}

struct GeoMapFocus: Equatable {
    var token: Int
    var coord: GeoCoord
}

struct GeoMapView: UIViewRepresentable {
    var pin: GeoCoord?
    var route: [GeoCoord]
    var focus: GeoMapFocus?
    var onTap: (GeoCoord) -> Void

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.mapType = .standard
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll

        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coord.handleTap(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)

        context.coordinator.map = map
        let center = (focus?.coord ?? GeoCoord(lat: 24.8741, lon: 118.6757)).coordinate
        map.setRegion(MKCoordinateRegion(center: center,
                                         span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)),
                      animated: false)
        context.coordinator.lastFocus = focus?.token
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let co = context.coordinator
        co.parent = self

        let pinKey = pin.map { "\($0.lat),\($0.lon)" } ?? "none"
        if co.lastPinKey != pinKey {
            co.lastPinKey = pinKey
            map.removeAnnotations(map.annotations.filter { $0 is MKPointAnnotation })
            if let pin {
                let a = MKPointAnnotation()
                a.coordinate = pin.coordinate
                a.title = "选点"
                map.addAnnotation(a)
            }
        }

        let routeKey = route.isEmpty ? "empty" : "\(route.count)-\(route.last!.lat),\(route.last!.lon)"
        if co.lastRouteKey != routeKey {
            co.lastRouteKey = routeKey
            map.removeOverlays(map.overlays)
            if route.count >= 2 {
                var coords = route.map { $0.coordinate }
                let line = MKPolyline(coordinates: &coords, count: coords.count)
                map.addOverlay(line)
                if co.lastFitKey != routeKey {
                    co.lastFitKey = routeKey
                    map.setVisibleMapRect(line.boundingMapRect,
                                          edgePadding: UIEdgeInsets(top: 36, left: 26, bottom: 36, right: 26),
                                          animated: true)
                }
            }
        }

        if let focus, co.lastFocus != focus.token {
            co.lastFocus = focus.token
            map.setRegion(MKCoordinateRegion(center: focus.coord.coordinate,
                                             span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)),
                          animated: true)
        }
    }

    final class Coord: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: GeoMapView
        weak var map: MKMapView?
        var lastPinKey = ""
        var lastRouteKey = ""
        var lastFitKey = ""
        var lastFocus: Int?

        init(_ parent: GeoMapView) { self.parent = parent }

        @objc func handleTap(_ g: UITapGestureRecognizer) {
            guard let map, g.state == .ended else { return }
            let point = g.location(in: map)
            let c = map.convert(point, toCoordinateFrom: map)
            parent.onTap(GeoCoord(lat: c.latitude, lon: c.longitude))
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                              shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation is MKPointAnnotation else { return nil }
            let id = "geo-pin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
            view.annotation = annotation
            view.markerTintColor = UIColor(Brand.accent)
            view.glyphImage = UIImage(systemName: "mappin")
            view.canShowCallout = false
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let line = overlay as? MKPolyline {
                let r = MKPolylineRenderer(polyline: line)
                r.strokeColor = UIColor(Brand.accent)
                r.lineWidth = 4
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

final class OneShotLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = OneShotLocator()

    private let manager = CLLocationManager()
    @Published var coordinate: GeoCoord?
    @Published var message: String?
    private var pending = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request() {
        pending = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            pending = false
            message = "定位权限被关闭，请到「设置 → 艺祥签 → 位置」允许"
        default:
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard pending else { return }
        let s = manager.authorizationStatus
        if s == .authorizedWhenInUse || s == .authorizedAlways {
            manager.requestLocation()
        } else if s == .denied || s == .restricted {
            pending = false
            message = "定位权限被关闭，请到「设置 → 艺祥签 → 位置」允许"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard pending else { return }
        pending = false
        if let last = locations.last {
            coordinate = GeoCoord(lat: last.coordinate.latitude, lon: last.coordinate.longitude)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        pending = false
        message = "暂时取不到当前位置，稍后再试"
    }
}

final class GPXParser: NSObject, XMLParserDelegate {
    private(set) var waypoints: [GeoPlace] = []
    private(set) var tracks: [GeoRoute] = []

    private var inWpt = false
    private var inTrk = false
    private var trackName = ""
    private var trackPoints: [GeoCoord] = []
    private var current: GeoCoord?
    private var text = ""
    private var wptName = ""

    static func parse(url: URL) -> (places: [GeoPlace], routes: [GeoRoute])? {
        guard let parser = XMLParser(contentsOf: url) else { return nil }
        let d = GPXParser()
        parser.delegate = d
        guard parser.parse() else { return nil }
        return (d.waypoints, d.tracks)
    }

    private func localName(_ name: String) -> String {
        let parts = name.split(separator: ":")
        return String(parts.last ?? Substring(name)).lowercased()
    }

    private func coord(_ attrs: [String: String]) -> GeoCoord? {
        guard let latS = attrs["lat"], let lonS = attrs["lon"],
              let lat = Double(latS), let lon = Double(lonS) else { return nil }
        return GeoCoord(lat: lat, lon: lon)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        text = ""
        switch localName(elementName) {
        case "wpt":
            inWpt = true
            wptName = ""
            current = coord(attributeDict)
        case "trk":
            inTrk = true
            trackName = ""
            trackPoints = []
        case "trkpt":
            current = coord(attributeDict)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch localName(elementName) {
        case "name":
            if inWpt { wptName = value }
            else if inTrk { trackName = value }
        case "wpt":
            if let c = current {
                waypoints.append(GeoPlace(name: wptName.isEmpty ? "GPX 航点" : wptName,
                                          lat: c.lat, lon: c.lon))
            }
            inWpt = false
            current = nil
        case "trkpt":
            if let c = current { trackPoints.append(c) }
            current = nil
        case "trk":
            if trackPoints.count >= 2 {
                tracks.append(GeoRoute(name: trackName.isEmpty ? "导入轨迹" : trackName,
                                       points: trackPoints))
            }
            inTrk = false
            trackPoints = []
        default:
            break
        }
    }
}

enum GPXWriter {
    static func make(places: [GeoPlace], routes: [GeoRoute]) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<gpx version=\"1.1\" creator=\"YixiangQian\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        for p in places {
            s += "  <wpt lat=\"\(p.lat)\" lon=\"\(p.lon)\"><name>\(esc(p.name))</name></wpt>\n"
        }
        for r in routes where r.points.count >= 2 {
            s += "  <trk><name>\(esc(r.name))</name><trkseg>\n"
            for c in r.points {
                s += "    <trkpt lat=\"\(c.lat)\" lon=\"\(c.lon)\"/>\n"
            }
            s += "  </trkseg></trk>\n"
        }
        s += "</gpx>\n"
        return s
    }

    private static func esc(_ t: String) -> String {
        t.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

enum FileShare {
    static func present(_ url: URL) {
        guard let top = topViewController() else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        top.present(vc, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
            ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        if let nav = top as? UINavigationController {
            return nav.visibleViewController ?? nav
        }
        return top
    }
}

enum GeoSheet: String, Identifiable {
    case save, input
    var id: String { rawValue }
}

@MainActor
struct LocationToolView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = GeoStore.shared
    @ObservedObject private var locator = OneShotLocator.shared

    @State private var pin: GeoCoord? = GeoCoord(lat: 24.8741, lon: 118.6757)
    @State private var focus: GeoMapFocus? = GeoMapFocus(token: 1,
                                                         coord: GeoCoord(lat: 24.8741, lon: 118.6757))
    @State private var focusToken = 1
    @State private var address = ""
    @State private var tab = 0

    @State private var geoSheet: GeoSheet?
    @State private var saveName = ""
    @State private var inputLat = ""
    @State private var inputLon = ""

    @State private var replay: GeoRoute?
    @State private var replayIndex = 0
    @State private var playing = false
    @State private var speed = 1.0
    @State private var timer: Timer?

    @State private var toast: String?
    @State private var toastWork: DispatchWorkItem?

    var body: some View {
        AppNavigation {
            ZStack {
                Brand.bgGradient.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        mapSection
                        coordSection
                        actionSection
                        segment
                        if tab == 0 { favoriteSection } else { routeSection }
                        Text("这里做的是坐标工具：选点、WGS-84 / GCJ-02 换算、收藏、GPX 导入导出和轨迹回放。它不会修改系统定位，也不会影响其他 App 的定位结果。")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 2)
                    }
                    .padding(16)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("定位工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        stopPlayback()
                        dismiss()
                    }
                    .foregroundColor(Brand.accent)
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .padding(.bottom, 28)
                        .transition(.opacity)
                }
            }
            .onChange(of: locator.coordinate) { c in
                guard let c else { return }
                setPin(c)
                focusOn(c)
            }
            .onChange(of: locator.message) { m in
                if let m { showToast(m) }
            }
            .sheet(item: $geoSheet) { item in
                switch item {
                case .save: saveSheet
                case .input: inputSheet
                }
            }
            .onDisappear { stopPlayback() }
        }
    }

    // MARK: 地图

    private var mapSection: some View {
        ZStack(alignment: .topLeading) {
            GeoMapView(pin: pin, route: replay?.points ?? [], focus: focus) { c in
                if playing {
                    playing = false
                    timer?.invalidate()
                }
                setPin(c)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Brand.stroke, lineWidth: 1)
            )

            Text("点地图选点")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Brand.textSecond)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Brand.card.opacity(0.94)))
                .padding(10)
        }
    }

    // MARK: 坐标

    private var coordSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pin {
                coordRow(title: "WGS-84（GPS）", value: pin.text) {
                    copy(pin.text, "已复制 WGS-84")
                }

                Rectangle().fill(Brand.stroke).frame(height: 1)

                coordRow(title: "GCJ-02（高德 / 腾讯）", value: GeoMath.wgs2gcj(pin).text) {
                    copy(GeoMath.wgs2gcj(pin).text, "已复制 GCJ-02")
                }

                if !address.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Brand.textMuted)
                        Text(address)
                            .font(.system(size: 12))
                            .foregroundColor(Brand.textSecond)
                            .lineSpacing(2)
                    }
                }
            } else {
                Text("在地图上点一下，或者按「我的位置」")
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textMuted)
            }
        }
        .brandCard()
    }

    private func coordRow(title: String, value: String, onCopy: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                Text(value)
                    .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(Brand.textPrimary)
            }
            Spacer(minLength: 0)
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.accent)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Brand.accent.opacity(0.12)))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 操作

    private var actionSection: some View {
        HStack(spacing: 10) {
            actionButton("我的位置", icon: "location.fill") {
                locator.request()
            }
            actionButton("保存收藏", icon: "star.fill") {
                saveName = ""
                geoSheet = .save
            }
            actionButton("输入坐标", icon: "square.and.pencil") {
                inputLat = pin.map { String(format: "%.6f", $0.lat) } ?? ""
                inputLon = pin.map { String(format: "%.6f", $0.lon) } ?? ""
                geoSheet = .input
            }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundColor(Brand.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Brand.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Brand.stroke, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 分段

    private var segment: some View {
        HStack(spacing: 4) {
            segmentButton("收藏 \(store.favorites.count)", index: 0)
            segmentButton("轨迹 \(store.routes.count)", index: 1)
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cardLight)
        )
    }

    private func segmentButton(_ title: String, index: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { tab = index }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(tab == index ? Brand.textPrimary : Brand.textMuted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(tab == index ? Brand.card : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: 收藏

    private var favoriteSection: some View {
        VStack(spacing: 0) {
            if store.favorites.isEmpty {
                emptyHint("还没有收藏。选好点后按「保存收藏」，下次直接点回来。")
            } else {
                ForEach(store.favorites) { p in
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 17))
                            .foregroundColor(Brand.accent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Brand.textPrimary)
                                .lineLimit(1)
                            Text(p.coord.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(Brand.textMuted)
                        }

                        Spacer(minLength: 0)

                        Button {
                            store.removePlace(p.id)
                            showToast("已删除")
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13))
                                .foregroundColor(Brand.textMuted)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        setPin(p.coord)
                        focusOn(p.coord)
                    }

                    if p.id != store.favorites.last?.id {
                        Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 42)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    // MARK: 轨迹

    private var routeSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                smallButton("导入 GPX", icon: "square.and.arrow.down") { importGPX() }
                smallButton("导出 GPX", icon: "square.and.arrow.up") { exportGPX() }
            }

            if let r = replay {
                VStack(spacing: 10) {
                    HStack {
                        Text(r.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(replayIndex + 1)/\(r.points.count)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Brand.textMuted)
                    }

                    HStack(spacing: 12) {
                        Button {
                            if playing {
                                playing = false
                                timer?.invalidate()
                            } else {
                                playing = true
                                scheduleTimer()
                            }
                        } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Brand.accent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            stopPlayback()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Brand.textSecond)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Brand.cardLight))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        ForEach([1.0, 2.0, 4.0], id: \.self) { s in
                            Button {
                                speed = s
                                if playing { scheduleTimer() }
                            } label: {
                                Text("\(Int(s))x")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(speed == s ? .white : Brand.textSecond)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(speed == s ? Brand.accent : Brand.cardLight)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .brandCard()
            }

            VStack(spacing: 0) {
                if store.routes.isEmpty {
                    emptyHint("还没有轨迹。导入一个 GPX 文件，就能在这里回放。")
                } else {
                    ForEach(store.routes) { r in
                        HStack(spacing: 10) {
                            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Brand.accent)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(Brand.textPrimary)
                                    .lineLimit(1)
                                Text("\(r.points.count) 个点")
                                    .font(.system(size: 11))
                                    .foregroundColor(Brand.textMuted)
                            }

                            Spacer(minLength: 0)

                            Button {
                                startPlayback(r)
                            } label: {
                                Text("回放")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Brand.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Brand.accent.opacity(0.12)))
                            }
                            .buttonStyle(.plain)

                            Button {
                                if replay?.id == r.id { stopPlayback() }
                                store.removeRoute(r.id)
                                showToast("已删除")
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundColor(Brand.textMuted)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)

                        if r.id != store.routes.last?.id {
                            Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 40)
                        }
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Brand.stroke, lineWidth: 1)
                    )
            )
        }
    }

    private func smallButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundColor(Brand.textSecond)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card)
            )
        }
        .buttonStyle(.plain)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(Brand.textMuted)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 18)
    }

    // MARK: 输入坐标

    private var saveSheet: some View {
        AppNavigation {
            ZStack {
                Brand.bgGradient.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    Text("给这个点起个名字，方便下次点回来。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)

                    field("名称", text: $saveName, placeholder: "例如：公司", keyboard: .default)

                    Text("坐标 \(pin?.text ?? "—")")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Brand.textSecond)

                    Button {
                        savePlace()
                    } label: {
                        Text("保存到收藏")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Brand.gradient)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("保存收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { geoSheet = nil }
                        .foregroundColor(Brand.textSecond)
                }
            }
        }
        .yxqDetents(medium: true)
    }

    private var inputSheet: some View {
        AppNavigation {
            ZStack {
                Brand.bgGradient.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    Text("按 WGS-84 输入纬度、经度，小数最多 6 位。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)

                    field("纬度", text: $inputLat, placeholder: "24.874100")
                    field("经度", text: $inputLon, placeholder: "118.675700")

                    Button {
                        applyInput()
                    } label: {
                        Text("定位到这个点")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Brand.gradient)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("输入坐标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { geoSheet = nil }
                        .foregroundColor(Brand.textSecond)
                }
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: GeoSheet) -> some View {
        switch item {
        case .save:
            saveSheet
        case .input:
            inputSheet
        }
    }

    private func field(_ title: String, text: Binding<String>, placeholder: String,
                       keyboard: UIKeyboardType = .numbersAndPunctuation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Brand.textSecond)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .font(.system(size: 15, design: .monospaced))
                .padding(.horizontal, 13)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Brand.stroke, lineWidth: 1)
                        )
                )
        }
    }

    // MARK: 逻辑

    private func setPin(_ c: GeoCoord) {
        pin = c
        lookup(c)
    }

    private func focusOn(_ c: GeoCoord) {
        focusToken += 1
        focus = GeoMapFocus(token: focusToken, coord: c)
    }

    private func lookup(_ c: GeoCoord) {
        let geo = CLGeocoder()
        geo.reverseGeocodeLocation(CLLocation(latitude: c.lat, longitude: c.lon)) { marks, _ in
            DispatchQueue.main.async {
                guard let p = marks?.first else { return }
                var parts: [String] = []
                for item in [p.name, p.subLocality, p.locality, p.subAdministrativeArea, p.administrativeArea, p.country] {
                    if let s = item, !s.isEmpty, !parts.contains(s) { parts.append(s) }
                }
                address = parts.joined(separator: " · ")
            }
        }
    }

    private func savePlace() {
        guard let pin else { return }
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addPlace(GeoPlace(name: name.isEmpty ? "未命名地点" : name, lat: pin.lat, lon: pin.lon))
        tab = 0
        geoSheet = nil
        showToast("已加入收藏")
    }

    private func applyInput() {
        guard let lat = Double(inputLat.trimmingCharacters(in: .whitespaces)),
              let lon = Double(inputLon.trimmingCharacters(in: .whitespaces)),
              lat >= -90, lat <= 90, lon >= -180, lon <= 180 else {
            showToast("坐标格式不对，纬度 -90~90，经度 -180~180")
            return
        }
        let c = GeoCoord(lat: lat, lon: lon)
        setPin(c)
        focusOn(c)
        geoSheet = nil
    }

    private func copy(_ text: String, _ hint: String) {
        UIPasteboard.general.string = text
        showToast(hint)
    }

    private func showToast(_ text: String) {
        toastWork?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) { toast = text }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.2)) { toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: GPX

    private func importGPX() {
        FilePickerCoordinator.present([.xml, .item]) { url in
            guard let url else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            guard let result = GPXParser.parse(url: url) else {
                showToast("GPX 解析失败，检查文件格式")
                return
            }
            for p in result.places { store.addPlace(p) }
            for r in result.routes { store.addRoute(r) }

            if result.places.isEmpty && result.routes.isEmpty {
                showToast("文件里没有找到坐标点")
            } else {
                tab = result.routes.isEmpty ? 0 : 1
                showToast("导入 \(result.places.count) 个地点、\(result.routes.count) 条轨迹")
            }
        }
    }

    private func exportGPX() {
        let text = GPXWriter.make(places: store.favorites, routes: store.routes)
        guard !store.favorites.isEmpty || !store.routes.isEmpty else {
            showToast("还没有收藏或轨迹可导出")
            return
        }
        let name = "艺祥签轨迹-\(Int(Date().timeIntervalSince1970)).gpx"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            FileShare.present(url)
        } catch {
            showToast("导出失败")
        }
    }

    // MARK: 回放

    private func startPlayback(_ r: GeoRoute) {
        stopPlayback()
        guard r.points.count >= 2 else {
            showToast("轨迹点太少，没法回放")
            return
        }
        replay = r
        replayIndex = 0
        playing = true
        setPin(r.points[0])
        focusOn(r.points[0])
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4 / max(speed, 0.5), repeats: true) { _ in
            guard let r = replay else { return }
            if replayIndex + 1 >= r.points.count {
                playing = false
                timer?.invalidate()
                return
            }
            replayIndex += 1
            let c = r.points[replayIndex]
            pin = c
            focusToken += 1
            focus = GeoMapFocus(token: focusToken, coord: c)
        }
    }

    private func stopPlayback() {
        playing = false
        timer?.invalidate()
        timer = nil
        replay = nil
        replayIndex = 0
    }
}
