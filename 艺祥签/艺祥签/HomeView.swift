//
//  HomeView.swift
//  艺祥签
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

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
                                VStack(spacing: 9) {
                                    ZStack {
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [t.color.opacity(0.22), t.color.opacity(0.09)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 62, height: 62)
                                        Circle()
                                            .stroke(t.color.opacity(0.16), lineWidth: 1)
                                            .frame(width: 62, height: 62)
                                        Image(systemName: t.icon)
                                            .font(.system(size: 24, weight: .semibold))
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
            if UdidFetcher.shared.readFromCerts() {
                state.showToast(.init(text: "已从证书读到 UDID：\(UdidFetcher.shared.udid)", isError: false))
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
        default:
            active = t
        }
    }

    // MARK: 工具定义

    static let tools: [ToolItem] = [
        ToolItem(title: "资讯信息", icon: "megaphone.fill", color: Color(hex: 0xFF8A4C), kind: .news),
        ToolItem(title: "UDID 检测", icon: "number.circle.fill", color: Color(hex: 0x2F6BFF), kind: .udid),
        ToolItem(title: "系统信息", icon: "info.circle.fill", color: Color(hex: 0xB05CF0), kind: .system),
        ToolItem(title: "证书检测", icon: "seal.fill", color: Color(hex: 0x3DDC97), kind: .cert),
        ToolItem(title: "修改 P12 密码", icon: "key.fill", color: Color(hex: 0xF6A03C), kind: .p12Password),
        ToolItem(title: "P12 签名 MobileConfig", icon: "signature", color: Color(hex: 0xC86BF0), kind: .p12Config),
        ToolItem(title: "SSL 签名 MobileConfig", icon: "lock.fill", color: Color(hex: 0x37D4E0), kind: .sslConfig),
        ToolItem(title: "开发者证书", icon: "hammer.fill", color: Color(hex: 0xE8574A), kind: .developer),
        ToolItem(title: "插件库", icon: "puzzlepiece.extension.fill", color: Color(hex: 0x3D8BFD), kind: .plugin),
        ToolItem(title: "应用砸壳", icon: "shippingbox.fill", color: Color(hex: 0x34C759), kind: .shell),
        ToolItem(title: "发卡商城", icon: "cart.fill", color: Color(hex: 0xF7913C), kind: .cardShop),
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
    case webdav, developer, source, shell, plugin, onlineSign, cardShop, account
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
    @State private var expandedCerts: Set<String> = []
    @State private var showCertInspect = false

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
        .sheet(isPresented: $showCertInspect) { CertInspectSheet() }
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
                InfoRow(label: "设备", value: state.user?.udid ?? "未获取", mono: true)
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
            Button {
                showCertInspect = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Brand.gradient))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("上传证书检测")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        Text("选 p12 + 描述文件，读出地区、团队、App ID、有效期、设备与权限")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                }
                .brandCard(padding: 14)
            }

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
                        sectionTitle("证书信息")
                        InfoRow(label: "证书类型", value: c.typeText)
                        InfoRow(label: "Bundle ID", value: c.bundleId.isEmpty ? "未读到" : c.bundleId, mono: true)
                        InfoRow(label: "Team ID", value: c.teamId.isEmpty ? "—" : c.teamId, mono: true)
                        if let teamName = c.teamName, !teamName.isEmpty {
                            InfoRow(label: "团队名称", value: teamName)
                        }
                        InfoRow(label: "生效时间", value: (c.notBefore?.isEmpty == false) ? c.notBefore! : "—")
                        InfoRow(label: "到期时间", value: c.expireAt.isEmpty ? "—" : c.expireAt)
                        InfoRow(label: "设备白名单", value: (c.allDevices == true) ? "不限设备（企业证书）" : "\(c.deviceCount) 台")
                        if let serial = c.serialNumber, !serial.isEmpty {
                            InfoRow(label: "证书序列号", value: serial, mono: true)
                        }
                        if let uuid = c.profileUuid, !uuid.isEmpty {
                            InfoRow(label: "描述文件 UUID", value: uuid, mono: true)
                        }
                        InfoRow(label: "p12 文件", value: c.hasP12 ? "已导入" : "缺失")
                        InfoRow(label: "描述文件", value: c.hasProfile ? "已导入" : "缺失（需补描述文件）")

                        if let ents = c.entitlements, !ents.isEmpty {
                            Divider().opacity(0.35)
                            sectionTitle("证书权限（\(ents.count) 项）")
                            let expanded = expandedCerts.contains(c.id)
                            let shown = expanded ? ents : Array(ents.prefix(4))
                            ForEach(shown, id: \.self) { line in
                                HStack(alignment: .top, spacing: 6) {
                                    Circle().fill(Brand.green.opacity(0.7))
                                        .frame(width: 4, height: 4).padding(.top, 6)
                                    Text(line)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(Brand.textSecond)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                            if ents.count > 4 {
                                Button(expanded ? "收起权限" : "查看全部 \(ents.count) 项权限") {
                                    if expanded { expandedCerts.remove(c.id) } else { expandedCerts.insert(c.id) }
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(Brand.cyan)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .brandCard(padding: 14)
                }
                Text("检测范围：本机已导入的证书文件（沙盒 Certs 目录），不请求服务器。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.textMuted)
            }

        case .developer:
            AppleDevView()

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

        case .p12Config:
            P12MobileConfigToolView()

        case .cardShop:
            CardShopView()

        case .sslConfig:
            P12MobileConfigToolView(sslMode: true)

        case .webdav:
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
    /// 插件库与软件源共用一套 UDID 解锁：源没解锁，这里也下不了
    @State private var needUnlock = false
    @State private var unlocked = true
    @State private var unlockURL = ""
    @State private var unlockCode = ""
    @State private var unlocking = false

    private var locked: Bool { needUnlock && !unlocked }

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
                    Text("插件由后台「插件库」同步，点「下载」直接存进 App，装好的会出现在「文件 → 插件」里。插件库与软件源共用同一套 UDID 解锁。")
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
            } else if locked {
                pluginLockedBlock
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

    // MARK: - 与软件源同步的解锁

    private var pluginLockedBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.orange)
                Text("本机 UDID 未解锁，插件库与软件源同步锁定")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
            }
            Text("插件库和「艺祥签源」共用同一套解锁：在软件源里输入解锁码把本机 UDID 登记后，这里会自动放开；也可以直接在下面输入同一个码。")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
                .lineSpacing(3)

            HStack(spacing: 10) {
                TextField("输入解锁码", text: $unlockCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Brand.background2)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Brand.stroke, lineWidth: 1))
                    )
                PrimaryButton(title: unlocking ? "解锁中…" : "解锁",
                              systemImage: "key.fill",
                              enabled: !unlocking && !unlockCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                              loading: unlocking) {
                    redeemPluginUnlock()
                }
                .frame(width: 108)
            }

            if let u = URL(string: unlockURL), !unlockURL.isEmpty {
                Button {
                    UIApplication.shared.open(u)
                } label: {
                    Text("去网页解锁")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.cyan)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Brand.card)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Brand.stroke, lineWidth: 1))
        )
    }

    private func redeemPluginUnlock() {
        let code = unlockCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let udid = state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            state.showToast(.init(text: "请输入解锁码", isError: true)); return
        }
        guard !udid.isEmpty else {
            state.showToast(.init(text: "还没有本机 UDID，请先到「我的」获取", isError: true)); return
        }
        unlocking = true
        Task {
            struct R: Decodable { let ok: Bool?; let message: String? }
            do {
                let r: R = try await APIClient.shared.post("/api/v1/appstore/unlock",
                                                           body: ["code": code, "udid": udid])
                if r.ok == true {
                    state.showToast(.init(text: r.message ?? "解锁成功", isError: false))
                    unlockCode = ""
                    await load()
                } else {
                    state.showToast(.init(text: r.message ?? "解锁码无效", isError: true))
                }
            } catch {
                state.showToast(.init(text: error.localizedDescription, isError: true))
            }
            unlocking = false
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
            var q: [String: String] = [:]
            let ud = state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ud.isEmpty { q["udid"] = ud }
            let payload: PluginLibraryPayload = try await APIClient.shared.get("/api/v1/plugins", query: q.isEmpty ? nil : q)
            items = payload.items ?? []
            needUnlock = payload.needUnlock ?? false
            unlocked = payload.unlocked ?? true
            unlockURL = payload.unlockUrl ?? ""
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
            // 顺手把本机序列号/机型补录到服务端，之后任何人查这个 UDID 都能看到
            Task { await state.syncUdid(value) }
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
        // DeviceInfo.serialNumber 内部已经做了三级回落：
        // MobileGestalt → IOKit → 描述文件回传的 SERIAL（系统主动上报，iOS 17+ 也拿得到）
        let serial = DeviceInfo.serialNumber
        let serialReadable = serial != "—" && !serial.isEmpty
        let fromProfile = !UdidFetcher.shared.serial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let basic = [
            UdidInfoLine("display", "平台", "ios"),
            UdidInfoLine("iphone", "类型", DeviceInfo.deviceType.lowercased()),
            UdidInfoLine("laptopcomputer", "型号", DeviceInfo.modelName),
            UdidInfoLine("number", "序列号", serialReadable ? serial : "未获取 · 点获取 UDID", mono: serialReadable),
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
            note: serialReadable
                ? (fromProfile
                    ? "序列号来自安装描述文件时系统主动上报的设备信息（和 UDID 同一次回传），iOS 17 及以上同样能拿到。已自动同步到云端，其他设备查这个 UDID 也能看到。"
                    : "以上为本机实时读取；序列号、Wi-Fi/蓝牙地址来自系统设备信息接口，换机或刷机会变化。序列号已自动同步到云端，其他设备查这个 UDID 也能看到。")
                : "还没拿到序列号：点一次「获取 UDID」，装完描述文件后系统会把 UDID 和序列号一起回传，iOS 17 及以上同样有效。本机 UDID、机型、ECID、芯片与硬件参数不受影响。"
        )
    }

    private func remoteResult(for value: String, payload: DeviceLookupPayload) -> UdidQueryResult {
        let hardware = (payload.model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let marketing = hardware.isEmpty
            ? ((payload.product ?? "").isEmpty ? "—" : DeviceInfo.modelName(for: payload.product ?? ""))
            : DeviceInfo.modelName(for: hardware)
        let type = hardware.lowercased().hasPrefix("ipad") ? "ipad" : "iphone"
        let serial = (payload.serial ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = [
            UdidInfoLine("display", "平台", "ios"),
            UdidInfoLine("iphone", "类型", type),
            UdidInfoLine("laptopcomputer", "型号", marketing),
            UdidInfoLine("number", "序列号", serial.isEmpty ? "未上报" : serial, mono: true),
            UdidInfoLine("cpu", "机型标识", hardware.isEmpty ? "—" : hardware, mono: true),
            UdidInfoLine("gear", "系统版本", payload.system ?? "—"),
            UdidInfoLine("number", "UDID", value, mono: true)
        ]
        return UdidQueryResult(
            udid: value,
            sections: [("查询结果", rows)],
            note: serial.isEmpty
                ? "这台设备还没上传过序列号。序列号由设备本机上报：在这台手机上打开艺祥签并保持登录，系统会自动补录，之后任何时候查这个 UDID 都能看到。"
                : nil
        )
    }

    private func openFetchPage() {
        guard state.isRegistered else {
            state.requestAuth(reason: "获取本机 UDID 前必须先注册账号", action: "udid")
            return
        }
        if fetcher.readFromCerts() {
            state.showToast(.init(text: "已从证书读到 UDID：\(fetcher.udid)", isError: false))
            return
        }
        guard let url = fetcher.beginFetch() else {
            state.showToast(.init(text: "本机服务没起来，请稍后重试", isError: true))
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
        let ud = UdidFetcher.shared.udid.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ud.isEmpty { comps.queryItems?.append(URLQueryItem(name: "udid", value: ud)) }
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
        // 以前把 UUID 拼进文件名（yxq-plugin-<UUID>-xxx.dylib），入库后插件名就变了。
        // 改成放在 UUID 临时目录里、文件名保持原样，入库拿到的就是真实插件名。
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yxq-plugin-\(UUID().uuidString)", isDirectory: true)
        let staged = stageDir.appendingPathComponent(displayName)
        do {
            try? FileManager.default.removeItem(at: stageDir)
            try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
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
                defer { try? FileManager.default.removeItem(at: stageDir) }
                do {
                    let added = try PluginStore.shared.add(fileURL: staged)
                    self.library[id] = added.fileName
                    self.persistLibrary()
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

// MARK: - 开发者：P8 账户（App Store Connect API Key）

/// 一个 P8 账户的元信息；私钥本体放钥匙串
struct P8Account: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var alias: String = ""
    var issuer: String = ""
    var keyId: String = ""
    var teamId: String = ""
    var checkedAt: String = ""
    var certCount: Int = 0
    var deviceCount: Int = 0
    var createdAt: String = ""

    var title: String {
        if !alias.isEmpty { return alias }
        if !keyId.isEmpty { return "Key " + keyId }
        return "未命名账户"
    }
}

final class P8AccountStore: ObservableObject {
    static let shared = P8AccountStore()

    @Published var accounts: [P8Account] = []
    @Published var activeId: String = ""

    private let listKey = "yxq.p8.accounts.list"
    private let activeKey = "yxq.p8.accounts.active"

    init() { reload() }

    var active: P8Account? {
        accounts.first { $0.id == activeId }
    }

    func secret(_ id: String) -> String {
        Keychain.read("p8." + id) ?? ""
    }

    func upsert(_ account: P8Account, p8: String) {
        if let idx = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[idx] = account
        } else {
            accounts.append(account)
        }
        let trimmed = p8.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Keychain.save("p8." + account.id, p8)
        }
        if activeId.isEmpty {
            activeId = account.id
        }
        persist()
    }

    func remove(_ account: P8Account) {
        accounts.removeAll { $0.id == account.id }
        Keychain.delete("p8." + account.id)
        if activeId == account.id {
            activeId = accounts.first?.id ?? ""
        }
        persist()
    }

    func setActive(_ id: String) {
        activeId = id
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
        UserDefaults.standard.set(activeId, forKey: activeKey)
    }

    func reload() {
        if let data = UserDefaults.standard.data(forKey: listKey),
           let list = try? JSONDecoder().decode([P8Account].self, from: data) {
            accounts = list
        }
        let saved = UserDefaults.standard.string(forKey: activeKey) ?? ""
        activeId = saved
        if !saved.isEmpty, !accounts.contains(where: { $0.id == saved }) {
            activeId = accounts.first?.id ?? ""
        }
    }
}

// MARK: - Apple Developer API 数据

struct AppleDevCert: Identifiable, Decodable, Hashable {
    var id: String
    var name: String
    var type: String
    var typeName: String
    var expire: String
    var serial: String
}

struct AppleDevDevice: Identifiable, Decodable, Hashable {
    var id: String
    var name: String
    var udid: String
    var status: String
}

struct AppleDevBundle: Identifiable, Decodable, Hashable {
    var id: String
    var identifier: String
    var name: String
}

struct AppleDevVerify: Decodable {
    var teamId: String?
    var issuer: String?
    var keyId: String?
    var certCount: Int?
    var deviceCount: Int?
    var bundleCount: Int?
    var checkedAt: String?
    var certs: [AppleDevCert]?
    var devices: [AppleDevDevice]?
    var bundles: [AppleDevBundle]?
}

struct AppleDevDeviceResult: Decodable {
    var id: String
    var udid: String
    var name: String
}

struct AppleDevCertResult: Decodable {
    var id: String
    var name: String
    var type: String
    var expire: String
    var certificate: String
    var privateKey: String
}

struct AppleDevBundleResult: Decodable {
    var id: String
    var identifier: String
}

struct AppleDevProfileResult: Decodable {
    var id: String
    var name: String
    var content: String
    var expire: String
}

/// 最近一次拉取的列表，供各表单复用
final class AppleDevSession: ObservableObject {
    static let shared = AppleDevSession()

    @Published var certs: [AppleDevCert] = []
    @Published var devices: [AppleDevDevice] = []
    @Published var bundles: [AppleDevBundle] = []

    func apply(_ v: AppleDevVerify) {
        certs = v.certs ?? []
        devices = v.devices ?? []
        bundles = v.bundles ?? []
    }
}

func appleDevErrorText(_ e: Error) -> String {
    if let api = e as? APIError, let text = api.errorDescription, !text.isEmpty {
        return text
    }
    return e.localizedDescription
}

// MARK: - 开发者主页面

struct AppleDevView: View {
    @ObservedObject private var store = P8AccountStore.shared
    @ObservedObject private var session = AppleDevSession.shared

    @State private var accountsOpen = false
    @State private var formKind: DevFormKind?
    @State private var busy = false
    @State private var tip = ""
    @State private var tipError = false
    @State private var checkedAt = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            banner

            if !tip.isEmpty {
                tipBar
            }

            apiKeySection
            accountSection
            quickSection
            certSection

            Text("P8 密钥只存在本机钥匙串；调用 Apple 接口时随请求发到你自己的服务器中转，服务端不落库、不写日志。")
                .font(.system(size: 11))
                .foregroundColor(Brand.textMuted)
                .lineSpacing(3)
        }
        .sheet(isPresented: $accountsOpen) {
            P8AccountListSheet()
        }
        .sheet(item: $formKind) { kind in
            DevFormSheet(kind: kind) { message, isError in
                tip = message
                tipError = isError
                Task { await refresh(silent: true) }
            }
        }
        .onAppear {
            guard let account = store.active, !store.secret(account.id).isEmpty else { return }
            Task { await refresh(silent: true) }
        }
    }

    // MARK: 顶部账户横幅

    private var banner: some View {
        Button {
            accountsOpen = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 44, height: 44)
                    Image(systemName: store.active == nil ? "person.badge.key.fill" : "checkmark.seal.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(store.active?.title ?? "未选择账户")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Text(bannerSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.92))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Brand.accent, Brand.accent.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var bannerSubtitle: String {
        guard let account = store.active else {
            return "点击添加或切换 P8 账户"
        }
        if account.teamId.isEmpty {
            return "Key " + account.keyId + " · 点此切换账户"
        }
        return "Team " + account.teamId + " · Key " + account.keyId
    }

    private var tipBar: some View {
        HStack(spacing: 8) {
            Image(systemName: tipError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundColor(tipError ? Brand.orange : Brand.green)
            Text(tip)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
                .lineSpacing(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.cardLight))
    }

    // MARK: API 密钥

    private var apiKeySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("API 密钥")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Brand.textSecond)

            Button {
                accountsOpen = true
            } label: {
                HStack {
                    Text("点击添加 P8 API 密钥")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Brand.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
            }
            .buttonStyle(.plain)

            Text("P8 密钥用于调用 Apple Developer API，可在 App Store Connect 后台创建。")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
                .lineSpacing(3)
                .padding(.horizontal, 2)
        }
    }

    // MARK: 账户信息

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("账户信息")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Brand.textSecond)

            if let account = store.active {
                VStack(spacing: 9) {
                    InfoRow(label: "账户备注", value: account.title)
                    InfoRow(label: "Team ID", value: account.teamId.isEmpty ? "—" : account.teamId, mono: true)
                    InfoRow(label: "Issuer ID", value: account.issuer, mono: true)
                    InfoRow(label: "Key ID", value: account.keyId, mono: true)
                    InfoRow(label: "最近验证", value: account.checkedAt.isEmpty ? "未验证" : account.checkedAt)
                    InfoRow(label: "证书 / 设备", value: "\(account.certCount) 张 / \(account.deviceCount) 台")
                }
                .brandCard()
            } else {
                Text("暂无账户信息")
                    .font(.system(size: 14))
                    .foregroundColor(Brand.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 17)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
            }
        }
    }

    // MARK: 快捷操作

    private var quickSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快捷操作")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Brand.textSecond)

            VStack(spacing: 0) {
                quickRow(icon: "arrow.triangle.2.circlepath", title: "刷新数据") {
                    Task { await refresh(silent: false) }
                }
                Divider().padding(.leading, 48)
                quickRow(icon: "iphone.gen3", title: "注册设备") { formKind = .device }
                Divider().padding(.leading, 48)
                quickRow(icon: "checkmark.seal.fill", title: "创建证书") { formKind = .cert }
                Divider().padding(.leading, 48)
                quickRow(icon: "doc.badge.plus", title: "创建描述文件") { formKind = .profile }
                Divider().padding(.leading, 48)
                quickRow(icon: "app.badge", title: "创建 Bundle ID") { formKind = .bundle }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
        }
    }

    private func quickRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Brand.accent)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(Brand.textPrimary)
                Spacer()
                if busy && title == "刷新数据" {
                    ProgressView().tint(Brand.accent).scaleEffect(0.7)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
        .buttonStyle(.plain)
    }

    // MARK: 证书管理

    private var certSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("证书管理 (\(session.certs.count))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.textSecond)
                Spacer()
                if busy {
                    ProgressView().tint(Brand.accent).scaleEffect(0.7)
                }
            }

            if session.certs.isEmpty {
                Text("暂无证书，点上方「创建证书」生成一张")
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 17)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(session.certs.enumerated()), id: \.element.id) { pair in
                        certRow(pair.element, last: pair.offset == session.certs.count - 1)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
            }
        }
    }

    private func certRow(_ cert: AppleDevCert, last: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 15))
                    .foregroundColor(Brand.green)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cert.name.isEmpty ? cert.typeName : cert.name)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                        .lineLimit(1)
                    Text(cert.typeName + " · 到期 " + (cert.expire.isEmpty ? "—" : cert.expire))
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if !last {
                Divider().padding(.leading, 48)
            }
        }
    }

    // MARK: 数据刷新

    private func refresh(silent: Bool) async {
        guard let account = store.active else {
            if !silent {
                tip = "请先添加并选择一个 P8 账户"
                tipError = true
            }
            return
        }
        let p8 = store.secret(account.id)
        guard !p8.isEmpty else {
            tip = "这个账户缺少 P8 私钥，请重新编辑后再试"
            tipError = true
            return
        }

        busy = true
        defer { busy = false }

        do {
            let result: AppleDevVerify = try await APIClient.shared.post("/api/v1/appledev/verify", body: [
                "issuer": account.issuer,
                "key_id": account.keyId,
                "p8": p8,
            ])
            session.apply(result)

            var updated = account
            if let team = result.teamId, !team.isEmpty {
                updated.teamId = team
            }
            updated.certCount = result.certCount ?? session.certs.count
            updated.deviceCount = result.deviceCount ?? session.devices.count
            updated.checkedAt = result.checkedAt ?? ""
            store.upsert(updated, p8: "")
            checkedAt = updated.checkedAt

            if !silent {
                tip = "已验证：\(updated.certCount) 张证书 · \(updated.deviceCount) 台设备 · \(session.bundles.count) 个 Bundle ID"
                tipError = false
            }
        } catch {
            tip = appleDevErrorText(error)
            tipError = true
        }
    }
}

enum DevFormKind: String, Identifiable {
    case device, cert, bundle, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .device: return "注册设备"
        case .cert: return "创建证书"
        case .bundle: return "创建 Bundle ID"
        case .profile: return "创建描述文件"
        }
    }
}

// MARK: - P8 账户列表

struct P8AccountListSheet: View {
    @ObservedObject private var store = P8AccountStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    if store.accounts.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "key.horizontal.fill")
                                .font(.system(size: 26))
                                .foregroundColor(Brand.textMuted)
                            Text("还没有 P8 账户")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Brand.textSecond)
                            Text("在 App Store Connect → 用户和访问 → 密钥 里生成 API 密钥，下载 .p8 文件后填进来。")
                                .font(.system(size: 11.5))
                                .foregroundColor(Brand.textMuted)
                                .multilineTextAlignment(.center)
                                .lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .padding(.horizontal, 16)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
                    } else {
                        ForEach(store.accounts) { account in
                            accountRow(account)
                        }
                    }

                    NavigationLink {
                        P8EditorPage(account: nil)
                    } label: {
                        Text("添加 P8 账户")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Brand.accent))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("P8 账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
    }

    private func accountRow(_ account: P8Account) -> some View {
        let isActive = store.activeId == account.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(isActive ? Brand.accent : Brand.textMuted.opacity(0.3))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                    Text(subtitle(account))
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Button {
                    store.setActive(account.id)
                } label: {
                    Text(isActive ? "当前" : "切换")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(isActive ? Brand.textMuted : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(isActive ? Brand.cardLight : Brand.accent))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 16) {
                NavigationLink {
                    P8EditorPage(account: account)
                } label: {
                    Text("编辑")
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.accent)
                }
                .buttonStyle(.plain)

                Button("删除") { store.remove(account) }
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.red)
                    .buttonStyle(.plain)
                Spacer()
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.card))
    }

    private func subtitle(_ account: P8Account) -> String {
        var parts: [String] = []
        if !account.keyId.isEmpty { parts.append("Key " + account.keyId) }
        if !account.teamId.isEmpty { parts.append("Team " + account.teamId) }
        if account.certCount > 0 { parts.append("\(account.certCount) 张证书") }
        return parts.isEmpty ? "未填写密钥信息" : parts.joined(separator: " · ")
    }
}

// MARK: - P8 账户编辑

struct P8EditorPage: View {
    @ObservedObject private var store = P8AccountStore.shared
    @Environment(\.dismiss) private var dismiss

    let account: P8Account?

    @State private var alias = ""
    @State private var issuer = ""
    @State private var keyId = ""
    @State private var p8 = ""
    @State private var error = ""
    @State private var loaded = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                inputRow("备注名（可选）", text: $alias, placeholder: "例如：公司开发者账号", mono: false)

                inputRow("Issuer ID", text: $issuer, placeholder: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", mono: true)

                inputRow("Key ID", text: $keyId, placeholder: "10 位，例如 ABCD123456", mono: true)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("P8 私钥")
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textMuted)
                        Spacer()
                        Button {
                            importP8()
                        } label: {
                            Text("从文件导入 .p8")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(Brand.accent)
                        }
                        .buttonStyle(.plain)
                    }

                    TextEditor(text: $p8)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Brand.textPrimary)
                        .frame(height: 150)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Brand.cardLight))
                        .disableAutocorrection(true)
                        .textInputAutocapitalization(.never)

                    if account != nil {
                        Text("已保存私钥；不修改就留空，需要换密钥时再粘贴新的。")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))

                Text("Issuer ID / Key ID 在 App Store Connect → 用户和访问 → 密钥 页面可以复制；.p8 文件只能下载一次，请妥善保存。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(3)

                if !error.isEmpty {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(Brand.red)
                }

                Button {
                    save()
                } label: {
                    Text("保存")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Brand.accent))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(16)
        }
        .background(Brand.bgGradient.ignoresSafeArea())
        .navigationTitle(account == nil ? "添加 P8 账户" : "编辑 P8 账户")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: prefill)
    }

    private func inputRow(_ title: String, text: Binding<String>, placeholder: String, mono: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
            TextField(placeholder, text: text)
                .font(.system(size: 14, design: mono ? .monospaced : .default))
                .foregroundColor(Brand.textPrimary)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
    }

    private func prefill() {
        guard !loaded else { return }
        loaded = true
        guard let account else { return }
        alias = account.alias
        issuer = account.issuer
        keyId = account.keyId
    }

    private func importP8() {
        FilePickerCoordinator.present { url in
            guard let url else { return }
            DispatchQueue.main.async {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    p8 = text
                    error = ""
                } else {
                    error = "读取文件失败，请确认是文本格式的 .p8"
                }
            }
        }
    }

    private func save() {
        let issuerText = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyText = keyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let p8Text = p8.trimmingCharacters(in: .whitespacesAndNewlines)

        if issuerText.isEmpty {
            error = "请填写 Issuer ID"
            return
        }
        if keyText.count < 6 {
            error = "请填写 Key ID（通常是 10 位）"
            return
        }
        let hasSavedSecret = account != nil && !store.secret(account!.id).isEmpty
        if p8Text.isEmpty && !hasSavedSecret {
            error = "请粘贴 .p8 私钥内容，或从文件导入"
            return
        }
        if !p8Text.isEmpty && !p8Text.contains("PRIVATE KEY") {
            error = "私钥内容里没有 BEGIN PRIVATE KEY，请粘贴完整文件"
            return
        }

        var target = account ?? P8Account()
        target.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        target.issuer = issuerText
        target.keyId = keyText
        if target.createdAt.isEmpty {
            target.createdAt = P8EditorPage.timestamp()
        }
        store.upsert(target, p8: p8Text)
        store.setActive(target.id)
        dismiss()
    }

    static func timestamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        df.locale = Locale(identifier: "zh_CN")
        return df.string(from: Date())
    }
}

// MARK: - 快捷操作表单

struct DevFormSheet: View {
    let kind: DevFormKind
    var onDone: (String, Bool) -> Void

    @ObservedObject private var store = P8AccountStore.shared
    @ObservedObject private var session = AppleDevSession.shared
    @Environment(\.dismiss) private var dismiss

    @State private var udid = ""
    @State private var deviceName = "我的设备"
    @State private var certType = "IOS_DISTRIBUTION"
    @State private var identifier = ""
    @State private var bundleName = ""
    @State private var profileName = ""
    @State private var profileType = "IOS_APP_ADHOC"
    @State private var bundleId = ""
    @State private var certIds: Set<String> = []
    @State private var deviceIds: Set<String> = []

    @State private var busy = false
    @State private var message = ""
    @State private var isError = false

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    if store.active == nil {
                        Text("还没有选择 P8 账户，先回到列表添加一个。")
                            .font(.system(size: 12.5))
                            .foregroundColor(Brand.orange)
                    }

                    formContent

                    if !message.isEmpty {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundColor(isError ? Brand.red : Brand.green)
                            .lineSpacing(2)
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 6) {
                            if busy {
                                ProgressView().tint(.white).scaleEffect(0.7)
                            }
                            Text(busy ? "处理中…" : "提交")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Brand.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .padding(.top, 2)
                }
                .padding(16)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
    }

    @ViewBuilder
    private var formContent: some View {
        switch kind {
        case .device:
            inputRow("设备 UDID", text: $udid, placeholder: "输入要注册的 UDID", mono: true)
            inputRow("设备名称", text: $deviceName, placeholder: "例如：我的 iPhone", mono: false)
            note("UDID 会在 Apple 开发者后台注册，每年最多 100 台设备。")

        case .cert:
            VStack(alignment: .leading, spacing: 8) {
                Text("证书类型")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
                Picker("证书类型", selection: $certType) {
                    Text("发布证书").tag("IOS_DISTRIBUTION")
                    Text("开发证书").tag("IOS_DEVELOPMENT")
                }
                .pickerStyle(.segmented)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
            note("服务端会本地生成新的 RSA 私钥与 CSR，再向 Apple 申请证书。私钥只在本次结果里出现一次。")

        case .bundle:
            inputRow("Bundle ID", text: $identifier, placeholder: "例如 com.yourname.app", mono: true)
            inputRow("显示名称", text: $bundleName, placeholder: "不填则用 Bundle ID", mono: false)
            note("Bundle ID 创建后长期有效，同一账号下不能重复。")

        case .profile:
            inputRow("描述文件名称", text: $profileName, placeholder: "例如 YXQ AdHoc", mono: false)

            VStack(alignment: .leading, spacing: 8) {
                Text("类型")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
                Picker("类型", selection: $profileType) {
                    Text("Ad Hoc").tag("IOS_APP_ADHOC")
                    Text("开发").tag("IOS_APP_DEVELOPMENT")
                    Text("商店").tag("IOS_APP_STORE")
                }
                .pickerStyle(.segmented)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))

            bundlePicker
            certPicker
            if profileType != "IOS_APP_STORE" {
                devicePicker
            }
            note("Ad Hoc / 开发描述文件必须勾选证书与设备；商店描述文件不需要设备。")

        }
    }

    private var bundlePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bundle ID")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
            if session.bundles.isEmpty {
                Text("列表为空，先点「刷新数据」，或去创建 Bundle ID")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textMuted)
            } else {
                Picker("Bundle ID", selection: $bundleId) {
                    Text("请选择").tag("")
                    ForEach(session.bundles) { item in
                        Text(item.identifier).tag(item.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
    }

    private var certPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择证书")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
            if session.certs.isEmpty {
                Text("没有可用证书，先创建一张")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textMuted)
            } else {
                VStack(spacing: 6) {
                    ForEach(session.certs) { cert in
                        selectRow(title: cert.name.isEmpty ? cert.typeName : cert.name,
                                  subtitle: cert.typeName + " · " + (cert.expire.isEmpty ? "—" : cert.expire),
                                  selected: certIds.contains(cert.id)) {
                            if certIds.contains(cert.id) {
                                certIds.remove(cert.id)
                            } else {
                                certIds.insert(cert.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
    }

    private var devicePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("选择设备 (\(deviceIds.count)/\(session.devices.count))")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
                Spacer()
                Button("全选") { deviceIds = Set(session.devices.map { $0.id }) }
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.accent)
                    .buttonStyle(.plain)
            }
            if session.devices.isEmpty {
                Text("没有已注册设备")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textMuted)
            } else {
                VStack(spacing: 6) {
                    ForEach(session.devices) { device in
                        selectRow(title: device.name.isEmpty ? device.udid : device.name,
                                  subtitle: device.udid,
                                  selected: deviceIds.contains(device.id)) {
                            if deviceIds.contains(device.id) {
                                deviceIds.remove(device.id)
                            } else {
                                deviceIds.insert(device.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
    }

    private func selectRow(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundColor(selected ? Brand.accent : Brand.textMuted.opacity(0.6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }

    private func inputRow(_ title: String, text: Binding<String>, placeholder: String, mono: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundColor(Brand.textMuted)
            TextField(placeholder, text: text)
                .font(.system(size: 14, design: mono ? .monospaced : .default))
                .foregroundColor(Brand.textPrimary)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(Brand.textMuted)
            .lineSpacing(3)
    }

    private func submit() {
        guard let account = store.active else {
            message = "请先添加并选择 P8 账户"
            isError = true
            return
        }
        let p8 = store.secret(account.id)
        guard !p8.isEmpty else {
            message = "这个账户缺少 P8 私钥，请重新编辑"
            isError = true
            return
        }

        busy = true
        message = ""

        Task {
            var body: [String: Any] = [
                "issuer": account.issuer,
                "key_id": account.keyId,
                "p8": p8,
            ]

            do {
                switch kind {
                case .device:
                    body["action"] = "register"
                    body["udid"] = udid.trimmingCharacters(in: .whitespacesAndNewlines)
                    body["name"] = deviceName
                    let result: AppleDevDeviceResult = try await APIClient.shared.post("/api/v1/appledev/devices", body: body)
                    finish("设备已注册：" + result.udid, false)

                case .cert:
                    body["action"] = "create"
                    body["type"] = certType
                    let result: AppleDevCertResult = try await APIClient.shared.post("/api/v1/appledev/certs", body: body)
                    finish("证书已创建：\(result.id)，到期 \(result.expire.isEmpty ? "—" : result.expire)", false)

                case .bundle:
                    body["action"] = "create"
                    body["identifier"] = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
                    body["name"] = bundleName
                    let result: AppleDevBundleResult = try await APIClient.shared.post("/api/v1/appledev/bundle", body: body)
                    finish("Bundle ID 已创建：" + result.identifier, false)

                case .profile:
                    body["action"] = "create"
                    body["name"] = profileName
                    body["type"] = profileType
                    body["bundle_id"] = bundleId
                    body["certificates"] = Array(certIds)
                    body["devices"] = Array(deviceIds)
                    let result: AppleDevProfileResult = try await APIClient.shared.post("/api/v1/appledev/profile", body: body)
                    finish("描述文件已创建：\(result.name)，到期 \(result.expire.isEmpty ? "—" : result.expire)", false)
                }
            } catch {
                busy = false
                message = appleDevErrorText(error)
                isError = true
                onDone(message, true)
            }
        }
    }

    private func finish(_ text: String, _ failed: Bool) {
        busy = false
        message = text
        isError = failed
        onDone(text, failed)
    }
}





// MARK: - P12 签名 MobileConfig

private struct P12MobileConfigToolView: View {
    @EnvironmentObject private var state: AppState

    /// true = 工具页的「SSL 签名 MobileConfig」，走同一套 PKCS#7 签名，只是证书类型和文案不同
    var sslMode: Bool = false

    @State private var configURL: URL?
    @State private var configName = "未选择"
    @State private var p12URL: URL?
    @State private var p12Name = "未选择"
    @State private var password = ""
    @State private var busy = false
    @State private var signedURL: URL?
    @State private var showShare = false

    private var configType: UTType {
        UTType(filenameExtension: "mobileconfig") ?? UTType(filenameExtension: "mobileprovision") ?? .data
    }

    private var p12Type: UTType {
        UTType(filenameExtension: "p12") ?? .data
    }

    private var certTypes: [UTType] {
        if sslMode, let pfx = UTType(filenameExtension: "pfx") {
            return [p12Type, pfx]
        }
        return [p12Type]
    }

    private var introText: String {
        sslMode
            ? "用 SSL 域名证书（.p12 / .pfx，含私钥）给 .mobileconfig 描述文件做 PKCS#7 签名。签完的描述文件能按证书链校验，适合企业分发、HTTPS 安装页这类场景。"
            : "用 p12 证书给 .mobileconfig 描述文件做 PKCS#7 签名。签名后文件可以被证书链校验，适合企业分发和自定义配置。"
    }

    private var p12Label: String {
        sslMode ? "SSL 证书（.p12 / .pfx）" : "P12 证书"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text(introText)
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(3)

                fileRow(icon: "doc.text.fill", color: Brand.cyan, title: "描述文件", value: configName, picked: configURL != nil) {
                    FilePickerCoordinator.present([configType]) { url in
                        guard let url else { return }
                        stage(url, ext: "mobileconfig") { local in
                            configURL = local
                            configName = url.lastPathComponent
                            signedURL = nil
                        }
                    }
                }

                fileRow(icon: "key.fill", color: Brand.orange, title: p12Label, value: p12Name, picked: p12URL != nil) {
                    FilePickerCoordinator.present(certTypes) { url in
                        guard let url else { return }
                        stage(url, ext: "p12") { local in
                            p12URL = local
                            p12Name = url.lastPathComponent
                            signedURL = nil
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("P12 密码").font(.system(size: 12.5)).foregroundColor(Brand.textSecond)
                    SecureField("导出 p12 时设置的密码", text: $password)
                        .textContentType(.password)
                        .padding(12)
                        .background(fieldBackground)
                }

                PrimaryButton(
                    title: busy ? "正在签名…" : "签名描述文件",
                    systemImage: "signature",
                    enabled: configURL != nil && p12URL != nil && !password.isEmpty && !busy,
                    loading: busy
                ) {
                    startSign()
                }

                Text("签名在服务端用 openssl 完成：文件通过 HTTPS 上传到你自己的服务器，签完立即删除临时文件，不留存 p12。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(2)
            }
            .brandCard(padding: 16)

            if let signedURL {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(Brand.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("签名完成")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Brand.textPrimary)
                        Text(signedURL.lastPathComponent)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Brand.textMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("分享 / 安装") { showShare = true }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.cyan)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.green.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.green.opacity(0.25), lineWidth: 1))
                )

                Text("分享面板里选「存储到文件」，再到「文件」App 里点这个描述文件即可安装。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }
        }
        .sheet(isPresented: $showShare) {
            if let signedURL {
                ActivitySheet(items: [signedURL])
            }
        }
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Brand.cardLight)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private func fileRow(icon: String, color: Color, title: String, value: String, picked: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                    Text(value)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
                Spacer()
                Text(picked ? "重新选择" : "选择文件")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(color)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Brand.card)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    private func stage(_ url: URL, ext: String, done: @escaping (URL) -> Void) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent("mc-\(UUID().uuidString).\(ext)")
        try? FileManager.default.removeItem(at: dst)
        do {
            try FileManager.default.copyItem(at: url, to: dst)
            done(dst)
            state.showToast(.init(text: "已选择 \(url.lastPathComponent)", isError: false))
        } catch {
            state.showToast(.init(text: "选择文件失败：\(error.localizedDescription)", isError: true))
        }
    }

    private func startSign() {
        guard let configURL, let p12URL else { return }
        guard state.isRegistered else {
            state.requestAuth(reason: "签名描述文件前必须先注册账号", action: "p12Config")
            return
        }
        busy = true
        let pwd = password
        Task {
            do {
                let output = try await APIClient.shared.signMobileConfig(configURL: configURL, p12URL: p12URL, password: pwd)
                await MainActor.run {
                    busy = false
                    signedURL = output
                    state.showToast(.init(text: "描述文件已签名", isError: false))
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

// MARK: - 发卡商城

struct CardShopView: View {
    @EnvironmentObject private var state: AppState

    @State private var payload: ShopListPayload?
    @State private var loading = false
    @State private var buying: ShopProduct?
    @State private var showOrders = false
    @State private var contact = ""
    @State private var placing = false
    @State private var placed: ShopOrder?
    @State private var payNote = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("发卡商城")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                    Text("解锁码 · 证书 · 自动发货")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                }
                Spacer()
                Button {
                    showOrders = true
                } label: {
                    Text("我的订单")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.cyan)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Brand.cyan.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            .brandCard(padding: 14)

            if let notice = payload?.notice, !notice.isEmpty {
                Text(notice)
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.orange)
                    .lineSpacing(3)
                    .brandCard(padding: 12)
            }

            if loading && payload == nil {
                HStack(spacing: 8) {
                    ProgressView().tint(Brand.cyan)
                    Text("正在加载商品…")
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
            } else if let list = payload?.list, !list.isEmpty {
                ForEach(list) { p in
                    productCard(p)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "cart")
                        .font(.system(size: 26, weight: .light))
                        .foregroundColor(Brand.textMuted)
                    Text("商城还没上架商品，请稍后再来")
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .brandCard()
            }

            Button {
                Task { await load() }
            } label: {
                Text("刷新商品")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Brand.textSecond)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.cardLight))
            }
            .buttonStyle(.plain)
        }
        .task { await load() }
        .sheet(item: $buying) { p in
            buySheet(p)
        }
        .sheet(isPresented: $showOrders) {
            ShopOrdersView()
                .environmentObject(state)
        }
    }

    private func productCard(_ p: ShopProduct) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill((p.type == "cert" ? Brand.green : Brand.orange).opacity(0.14))
                    Image(systemName: p.type == "cert" ? "checkmark.seal.fill" : "key.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(p.type == "cert" ? Brand.green : Brand.orange)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(p.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                            .lineLimit(1)
                        if let badge = p.badge, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Brand.red))
                        }
                    }
                    Text(p.typeName ?? "")
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.textMuted)
                    if let d = p.description, !d.isEmpty {
                        Text(d)
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textSecond)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .center, spacing: 8) {
                Text(p.priceText ?? "—")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Brand.red)
                if let days = p.days, days > 0 {
                    Text("\(days) 天")
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.textMuted)
                }
                Text(stockText(p))
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
                Spacer()
                Button {
                    if !state.isRegistered {
                        state.requestAuth(reason: "下单前请先注册账号", action: "cardShop")
                        return
                    }
                    contact = state.user?.qqEmail ?? ""
                    placed = nil
                    buying = p
                } label: {
                    Text(p.soldOut == true ? "已售罄" : "立即购买")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(p.soldOut == true ? Brand.textMuted : Brand.cyan))
                }
                .buttonStyle(.plain)
                .disabled(p.soldOut == true)
            }
        }
        .brandCard(padding: 14)
    }

    private func stockText(_ p: ShopProduct) -> String {
        if p.soldOut == true { return "无货" }
        if p.unlimited == true { return "库存充足" }
        return "剩 \(p.stock ?? 0) 件"
    }

    private func buySheet(_ p: ShopProduct) -> some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Brand.textPrimary)
                            Text("\(p.typeName ?? "") · \(p.priceText ?? "")")
                                .font(.system(size: 12))
                                .foregroundColor(Brand.textMuted)
                        }
                        Spacer()
                    }
                    .brandCard()

                    if let placed {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green)
                                Text("下单成功")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Brand.textPrimary)
                            }
                            Text("订单号 \(placed.orderNo)")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundColor(Brand.textPrimary)
                            Text(payNote.isEmpty ? "请联系客服付款，付款后由管理员发货。" : payNote)
                                .font(.system(size: 12.5))
                                .foregroundColor(Brand.textSecond)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 10) {
                                Button {
                                    UIPasteboard.general.string = placed.orderNo
                                    state.showToast(.init(text: "订单号已复制", isError: false))
                                } label: {
                                    Text("复制订单号")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(Brand.cyan)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(Brand.cyan.opacity(0.14)))
                                }
                                .buttonStyle(.plain)
                                if let c = payload?.contact, !c.isEmpty {
                                    Button {
                                        UIPasteboard.general.string = c
                                        state.showToast(.init(text: "客服联系方式已复制", isError: false))
                                    } label: {
                                        Text("复制客服")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(Brand.orange)
                                            .padding(.horizontal, 12).padding(.vertical, 7)
                                            .background(Capsule().fill(Brand.orange.opacity(0.14)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .brandCard(padding: 16)
                        Text("发货后可在「我的订单」里查看解锁码或证书信息。")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("联系方式（QQ / 微信）")
                                .font(.system(size: 12.5))
                                .foregroundColor(Brand.textSecond)
                            TextField("方便客服联系你", text: $contact)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Brand.cardLight)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                                )
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                            if let udid = state.user?.udid, !udid.isEmpty {
                                Text("设备 UDID：\(udid)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Brand.textMuted)
                                    .lineLimit(1)
                            } else if p.type == "cert" {
                                Text("购买证书需要先获取本机 UDID，请到「我的」获取。")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(Brand.orange)
                            }
                            Text(payNote.isEmpty ? "下单后请联系客服付款，付款后由管理员确认发货。" : payNote)
                                .font(.system(size: 11.5))
                                .foregroundColor(Brand.textMuted)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .brandCard(padding: 16)

                        PrimaryButton(
                            title: placing ? "正在下单…" : "确认下单",
                            systemImage: "cart.fill",
                            enabled: !placing && !contact.trimmingCharacters(in: .whitespaces).isEmpty,
                            loading: placing
                        ) {
                            place(p)
                        }
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("购买")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { buying = nil }.foregroundColor(Brand.cyan)
                }
            }
        }
    }

    private func load() async {
        loading = true
        do {
            let p: ShopListPayload = try await APIClient.shared.get("/api/v1/shop/list")
            payload = p
            payNote = p.payNote ?? ""
        } catch {
            if payload == nil {
                state.showToast(.init(text: error.localizedDescription, isError: true))
            }
        }
        loading = false
    }

    private func place(_ p: ShopProduct) {
        let body: [String: Any] = [
            "product_id": p.id,
            "contact": contact.trimmingCharacters(in: .whitespaces),
        ]
        placing = true
        Task {
            do {
                let r: ShopOrderResult = try await APIClient.shared.post("/api/v1/shop/order", body: body)
                await MainActor.run {
                    placing = false
                    placed = r.order
                    payNote = r.payNote ?? payNote
                    state.showToast(.init(text: "下单成功，请联系客服付款", isError: false))
                }
            } catch {
                await MainActor.run {
                    placing = false
                    state.showToast(.init(text: error.localizedDescription, isError: true))
                }
            }
        }
    }
}

struct ShopOrdersView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var orders: [ShopOrder] = []
    @State private var loading = false
    @State private var payNote = ""
    @State private var contact = ""

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    if loading && orders.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().tint(Brand.cyan)
                            Text("正在加载订单…")
                                .font(.system(size: 12.5))
                                .foregroundColor(Brand.textMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else if orders.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 26, weight: .light))
                                .foregroundColor(Brand.textMuted)
                            Text("还没有订单")
                                .font(.system(size: 12.5))
                                .foregroundColor(Brand.textMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                        .brandCard()
                    } else {
                        ForEach(orders) { o in
                            orderCard(o)
                        }
                    }

                    if !payNote.isEmpty {
                        Text(payNote)
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(3)
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("我的订单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise").foregroundColor(Brand.textMuted)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .task { await load() }
    }

    private func orderCard(_ o: ShopOrder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(o.productName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(o.statusName ?? "—")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(statusColor(o))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(statusColor(o).opacity(0.14)))
            }
            Text("订单号 \(o.orderNo) · \(o.priceText ?? "")")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Brand.textMuted)
            if let d = o.createdAt, !d.isEmpty {
                Text(shortDate(d))
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
            }

            if let secret = o.secret, !secret.isEmpty {
                HStack(spacing: 8) {
                    Text(secret)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(Brand.green)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = secret
                        state.showToast(.init(text: "已复制", isError: false))
                    } label: {
                        Text("复制")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Brand.cyan)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Brand.cyan.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.green.opacity(0.08)))
            }

            if o.isPending {
                HStack(spacing: 10) {
                    if !contact.isEmpty {
                        Button {
                            UIPasteboard.general.string = contact
                            state.showToast(.init(text: "客服联系方式已复制", isError: false))
                        } label: {
                            Text("复制客服")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(Brand.orange)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(Brand.orange.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        cancel(o)
                    } label: {
                        Text("取消订单")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Brand.textSecond)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Brand.cardLight))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
        }
        .brandCard(padding: 14)
    }

    private func statusColor(_ o: ShopOrder) -> Color {
        switch o.status ?? "" {
        case "delivered": return Brand.green
        case "paid": return Brand.cyan
        case "canceled": return Brand.textMuted
        default: return Brand.orange
        }
    }

    private func load() async {
        loading = true
        do {
            let p: ShopOrdersPayload = try await APIClient.shared.get("/api/v1/shop/orders")
            orders = p.list
            payNote = p.payNote ?? ""
            contact = p.contact ?? ""
        } catch {
            state.showToast(.init(text: error.localizedDescription, isError: true))
        }
        loading = false
    }

    private func cancel(_ o: ShopOrder) {
        Task {
            do {
                let _: [String: Bool] = try await APIClient.shared.post("/api/v1/shop/order/cancel", body: ["order_no": o.orderNo])
                await MainActor.run {
                    state.showToast(.init(text: "订单已取消", isError: false))
                }
                await load()
            } catch {
                await MainActor.run {
                    state.showToast(.init(text: error.localizedDescription, isError: true))
                }
            }
        }
    }
}


// MARK: - 上传证书检测

private struct CertInspectSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var p12URL: URL?
    @State private var provURL: URL?
    @State private var p12Name = ""
    @State private var provName = ""
    @State private var password = ""
    @State private var busy = false
    @State private var errorText: String?
    @State private var result: LocalCertStore.CertInspection?
    @State private var showDevices = false
    @State private var showEnts = false

    private var p12Type: UTType { UTType(filenameExtension: "p12") ?? .data }
    private var provType: UTType { UTType(filenameExtension: "mobileprovision") ?? .data }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let r = result {
                        resultCard(r)
                    } else {
                        formCard
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("证书检测")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
    }

    // MARK: 表单

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("上传 p12 和描述文件，直接读出证书与描述文件的参数。文件只在本地解析，不上传、不保存。")
                .font(.system(size: 12))
                .foregroundColor(Brand.textSecond)
                .lineSpacing(3)

            fileRow(icon: "key.fill", color: Brand.orange, title: "P12 证书（必选）",
                    value: p12Name.isEmpty ? "未选择" : p12Name, picked: p12URL != nil) {
                FilePickerCoordinator.present([p12Type]) { url in
                    if let url {
                        p12URL = url
                        p12Name = url.lastPathComponent
                        errorText = nil
                    }
                }
            }

            fileRow(icon: "doc.text.fill", color: Brand.cyan, title: "描述文件（可选）",
                    value: provName.isEmpty ? "未选择" : provName, picked: provURL != nil) {
                FilePickerCoordinator.present([provType]) { url in
                    if let url {
                        provURL = url
                        provName = url.lastPathComponent
                        errorText = nil
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("p12 密码")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textSecond)
                SecureField("证书导出时设置的密码", text: $password)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.system(size: 14))
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                    )
            }

            if let errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(Brand.red)
            }

            PrimaryButton(title: busy ? "检测中…" : "开始检测",
                          systemImage: "magnifyingglass",
                          enabled: p12URL != nil && !busy,
                          loading: busy) {
                start()
            }
        }
        .brandCard(padding: 16)
    }

    // MARK: 结果

    private func resultCard(_ r: LocalCertStore.CertInspection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("检测结果")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Spacer()
                TagView(text: r.certValid ? "有效" : "已过期", color: r.certValid ? Brand.green : Brand.red)
            }

            row("地区", r.country.isEmpty ? "—" : r.country)
            row("Apple ID", r.teamId.isEmpty ? "—" : r.teamId, mono: true)
            row("证书创建", r.certCreated.isEmpty ? "—" : r.certCreated, mono: true)
            row("证书过期", r.certExpire.isEmpty ? "—" : r.certExpire, mono: true)
            row("证书状态", r.certValid ? "有效" : "已过期", color: r.certValid ? Brand.green : Brand.red)
            row("描述文件", r.profileName.isEmpty ? "未提供" : r.profileName)
            row("UUID", r.profileUuid.isEmpty ? "—" : r.profileUuid, mono: true)
            row("团队", teamText(r))
            row("App ID", r.appId.isEmpty ? "—" : r.appId, mono: true)
            row("创建时间", r.profileCreated.isEmpty ? "—" : r.profileCreated, mono: true)
            row("过期时间", r.profileExpire.isEmpty ? "—" : r.profileExpire, mono: true)

            Button {
                showDevices.toggle()
            } label: {
                rowInner("设备数", r.allDevices ? "不限设备" : "\(r.devices.count)",
                         chevron: !r.devices.isEmpty)
            }

            if showDevices, !r.devices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(r.devices, id: \.self) { d in
                        Text(d)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(Brand.textSecond)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.background2))
            }

            Button {
                showEnts.toggle()
            } label: {
                rowInner("权限数", "\(r.entitlements.count)", chevron: !r.entitlements.isEmpty)
            }

            if showEnts, !r.entitlements.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(r.entitlements, id: \.self) { line in
                        HStack(alignment: .top, spacing: 6) {
                            Circle().fill(Brand.green.opacity(0.7))
                                .frame(width: 4, height: 4).padding(.top, 6)
                            Text(line)
                                .font(.system(size: 11.5))
                                .foregroundColor(Brand.textSecond)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.background2))
            }

            PrimaryButton(title: "重新检测", systemImage: "arrow.clockwise", enabled: !busy) {
                result = nil
                showDevices = false
                showEnts = false
                errorText = nil
            }
            .padding(.top, 4)
        }
        .brandCard(padding: 16)
    }

    private func teamText(_ r: LocalCertStore.CertInspection) -> String {
        if r.teamName.isEmpty, r.teamId.isEmpty { return "—" }
        if r.teamName.isEmpty { return r.teamId }
        if r.teamId.isEmpty { return r.teamName }
        return "\(r.teamName)（\(r.teamId)）"
    }

    private func row(_ label: String, _ value: String, mono: Bool = false, color: Color? = nil) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundColor(color ?? Brand.textPrimary)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func rowInner(_ label: String, _ value: String, chevron: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(Brand.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Brand.textMuted)
                    .rotationEffect(.degrees(showDevices || showEnts ? 90 : 0))
            }
        }
    }

    private func fileRow(icon: String, color: Color, title: String, value: String, picked: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(color)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                    Text(value)
                        .font(.system(size: 11))
                        .foregroundColor(picked ? Brand.textSecond : Brand.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(picked ? "重选" : "选择")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Brand.cyan)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Brand.cardLight)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )
        }
    }

    private func start() {
        guard let p12 = p12URL else { return }
        errorText = nil
        busy = true
        Task {
            do {
                let r = try LocalCertStore.inspect(p12: p12, password: password, prov: provURL)
                result = r
                showDevices = false
                showEnts = false
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}