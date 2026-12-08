//
//  MeView.swift
//  艺祥签
//

import SwiftUI
import UIKit

struct MeView: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var state: AppState

    @AppStorage("yxq.appearance") private var appearance = "system"
    @AppStorage("yxq.accent") private var accentKey = "default"

    @ObservedObject private var udidFetcher = UdidFetcher.shared
    @ObservedObject private var certs = LocalCertStore.shared
    @State private var showUdidHelp = false
    @State private var showCertUdidPicker = false
    @State private var certUdidCandidates: [String] = []
    @State private var showManualUdid = false
    @State private var showCert = false
    @State private var showAccountEdit = false
    @State private var manualUdid = ""

    @State private var showAbout = false
    @State private var showAppearance = false
    @State private var showTheme = false
    @State private var showLaunch = false
    @State private var showThemeSettings = false
    @State private var showWechat = false
    @State private var checking = false
    @State private var cacheText = "—"
    @State private var clearing = false

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        section("账号") { accountCard }
                        section("设备") { udidCard }
                        section("证书") {
                            row(icon: "checkmark.seal.fill", color: Brand.green,
                                title: "本地证书", value: certs.items.isEmpty ? "未导入" : "\(certs.items.count) 张") {
                                showCert = true
                            }
                        }
                        section("外观设置") { appearanceCard }
                        section("社区") { communityCard }
                        section("关于") { aboutCard }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .refreshable {
                    await state.refreshMe()
                    await state.loadConfig()
                }
            }
        }
        .sheet(isPresented: $showThemeSettings) {
            ThemeSettingsView().yxqDetents(large: true)
        }
        .sheet(isPresented: $showAbout) { aboutSheet }
        .sheet(isPresented: $showAppearance) { appearanceSheet }
        .sheet(isPresented: $showTheme) { themeSheet }
        .sheet(isPresented: $showLaunch) { launchSheet }
        .sheet(isPresented: $showUdidHelp) { udidHelpSheet }
        .sheet(isPresented: $showCertUdidPicker) { certUdidPicker }
        .sheet(isPresented: $showManualUdid) { manualUdidSheet }
        .sheet(isPresented: $showCert) { CertView() }
        .sheet(isPresented: $showAccountEdit) { AccountEditView() }
        .overlay { if showWechat { wechatCard } }
        .task {
            await state.refreshMe()
            await refreshCacheSize()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            // 回到前台只看本机有没有收到回传，不向服务器查询
            if !udidFetcher.udid.isEmpty { showUdidHelp = false }
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        Text("我的")
            .font(.system(size: 19, weight: .semibold))
            .foregroundColor(Brand.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
    }

    // MARK: - 账号

    private var accountCard: some View {
        Button {
            if state.isRegistered {
                showAccountEdit = true
            } else {
                state.requestAuth(reason: "注册账号后才能获取 UDID 和使用签名")
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(state.isRegistered ? Brand.green.opacity(0.16) : Brand.orange.opacity(0.14))
                    Image(systemName: state.isRegistered ? "person.crop.circle.fill" : "person.crop.circle.badge.plus")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(state.isRegistered ? Brand.green : Brand.orange)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(state.isRegistered ? (state.user?.username ?? "已注册") : "注册 / 登录")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        if state.isRegistered {
                            Text("已注册")
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Brand.green.opacity(0.16)))
                                .foregroundColor(Brand.green)
                        }
                    }
                    Text(state.isRegistered
                         ? (state.user?.qqEmail ?? "已绑定 QQ 邮箱")
                         : "用账号、密码和 QQ 邮箱注册，注册后才能获取 UDID")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if state.isRegistered {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                } else {
                    Text("去注册")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Brand.orange.opacity(0.16)))
                        .foregroundColor(Brand.orange)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 设备 UDID

    private var effectiveUdid: String {
        state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var udidDisplay: String {
        guard !effectiveUdid.isEmpty else { return "未获取" }
        guard udidFetcher.udid == effectiveUdid, !udidFetcher.extras.isEmpty else { return effectiveUdid }
        return "\(effectiveUdid) · \(udidFetcher.extras)"
    }

    private var udidCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.cyan.opacity(0.14))
                    Image(systemName: "iphone.gen3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Brand.cyan)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 4) {
                    Text("本机 UDID")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                    Text(udidDisplay)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(effectiveUdid.isEmpty ? Brand.textMuted : Brand.textSecond)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)

                Button { fetchUdid() } label: {
                    Text(effectiveUdid.isEmpty ? "获取" : "重新获取")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Brand.cyan.opacity(0.16)))
                        .foregroundColor(Brand.cyan)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(height: 66)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !effectiveUdid.isEmpty else { return }
                copyUdid()
            }

            Rectangle().fill(Brand.stroke).frame(height: 1)

            HStack(spacing: 10) {
                Button { copyUdid() } label: { udidAction("复制 UDID", icon: "doc.on.doc") }
                    .buttonStyle(.plain)
                Rectangle().fill(Brand.stroke).frame(width: 1, height: 22)
                Button {
                    guard state.isRegistered else {
                        state.requestAuth(reason: "手动填写 UDID 前必须先注册账号")
                        return
                    }
                    manualUdid = effectiveUdid
                    showManualUdid = true
                } label: { udidAction("手动填写", icon: "square.and.pencil") }
                    .buttonStyle(.plain)
            }
            .padding(.vertical, 11)
        }
    }

    private func udidAction(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 12))
            Text(title).font(.system(size: 12.5))
        }
        .foregroundColor(Brand.textSecond)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func fetchUdid() {
        guard state.isRegistered else {
            state.requestAuth(reason: "获取本机 UDID 前必须先注册账号", action: "udid")
            return
        }
        // 已导入证书的描述文件里就有设备清单，只有一台时直接用，不必再装描述文件
        if UdidFetcher.shared.readFromCerts() {
            state.showToast(.init(text: "已从证书读到 UDID：\(UdidFetcher.shared.udid)", isError: false))
            return
        }
        guard let url = UdidFetcher.shared.beginFetch() else {
            state.showToast(.init(text: "本机服务没起来，请稍后重试", isError: true))
            return
        }
        showUdidHelp = true
        UIApplication.shared.open(url)
    }

    private func copyUdid() {
        guard !effectiveUdid.isEmpty else {
            state.showToast(.init(text: "还没有 UDID，先点右侧「获取」", isError: true))
            return
        }
        UIPasteboard.general.string = effectiveUdid
        state.showToast(.init(text: "UDID 已复制", isError: false))
    }

    /// 描述文件里授权了多台设备时，让用户自己点哪一台是本机
    private var certUdidPicker: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("已导入的描述文件里授权了 \(certUdidCandidates.count) 台设备，点一下哪台是本机。")
                        .font(.system(size: 13))
                        .foregroundColor(Brand.textSecond)
                        .lineSpacing(3)
                    ForEach(certUdidCandidates, id: \.self) { one in
                        Button {
                            UdidFetcher.shared.save(one, info: "来自已导入证书的描述文件")
                            state.showToast(.init(text: "已设为本机 UDID", isError: false))
                            showCertUdidPicker = false
                            showUdidHelp = false
                        } label: {
                            HStack {
                                Text(one)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundColor(Brand.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11))
                                    .foregroundColor(Brand.textMuted)
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("选择本机 UDID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showCertUdidPicker = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    private var udidHelpSheet: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("已在 Safari 打开安装页，按下面 4 步走完就能拿到 UDID：")
                        .font(.system(size: 13))
                        .foregroundColor(Brand.textSecond)
                        .lineSpacing(4)

                    ForEach(Array([
                        "在 Safari 页面点「安装描述文件」，弹「此网站正尝试下载配置描述文件」时点「允许」",
                        "自动跳到「设置」→ 点「已下载描述文件」→「安装」→ 输入锁屏密码 →「安装」",
                        "看到「完成」后回到 Safari 页面，点绿色「回到艺祥签」按钮",
                        "回到 App 后这里会自动显示 UDID；一分钟内没显示，就点下面的「检查 UDID」"
                    ].enumerated()), id: \.offset) { idx, s in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Brand.cyan))
                            Text(s)
                                .font(.system(size: 13))
                                .foregroundColor(Brand.textPrimary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("说明：这个描述文件只用来读取 UDID，安装后可随时在「设置 → 通用 → VPN与设备管理」里删掉。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)

                    PrimaryButton(title: "我已装好，重新检查", systemImage: "checkmark.circle") {
                        // 只查本机已经收到的结果，不联网、不问服务器
                        if udidFetcher.udid.isEmpty {
                            state.showToast(.init(text: "本机还没收到回传，确认描述文件已装完，或点下面重新获取", isError: true))
                        } else {
                            state.showToast(.init(text: "已获取：\(udidFetcher.udid)", isError: false))
                            showUdidHelp = false
                        }
                    }

                    // 装描述文件走不通时的两条备用路，都在本机完成
                    PrimaryButton(title: "从已导入证书读取", systemImage: "doc.badge.gearshape") {
                        let list = UdidFetcher.shared.candidatesFromCerts()
                        if list.isEmpty {
                            state.showToast(.init(text: "已导入的描述文件里没有设备清单（企业证书不带清单）", isError: true))
                        } else if list.count == 1 {
                            UdidFetcher.shared.readFromCerts()
                            state.showToast(.init(text: "已获取：\(list[0])", isError: false))
                            showUdidHelp = false
                        } else {
                            certUdidCandidates = list
                            showCertUdidPicker = true
                        }
                    }

                    PrimaryButton(title: "重新获取（本机）", systemImage: "arrow.triangle.2.circlepath") {
                        guard let url = UdidFetcher.shared.beginFetch() else {
                            state.showToast(.init(text: "本机服务没起来，请稍后重试", isError: true))
                            return
                        }
                        UIApplication.shared.open(url)
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("获取 UDID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showUdidHelp = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    private var manualUdidSheet: some View {
        AppNavigation {
            VStack(alignment: .leading, spacing: 16) {
                Text("从电脑（iTunes / 爱思助手）或其他工具查到 UDID 后，粘贴到这里保存。")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(3)

                TextField("例如 00008030-000A1B2C3D4E5F60", text: $manualUdid)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundColor(Brand.textPrimary)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                    )

                PrimaryButton(title: "保存 UDID", systemImage: "checkmark") {
                    guard state.isRegistered else {
                        state.requestAuth(reason: "保存 UDID 前必须先注册账号")
                        return
                    }
                    let v = manualUdid.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard v.count >= 20 else {
                        state.showToast(.init(text: "UDID 长度不对，请检查", isError: true))
                        return
                    }
                    UdidFetcher.shared.save(v)
                    state.showToast(.init(text: "已保存 UDID", isError: false))
                    showManualUdid = false
                }

                Spacer()
            }
            .padding(18)
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("手动填写 UDID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showManualUdid = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true)
    }

    // MARK: - 分组容器

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(Brand.textMuted)
                .padding(.leading, 8)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Brand.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Brand.stroke, lineWidth: 1)
                    )
            )
        }
    }

    private func row(icon: String,
                     color: Color,
                     title: String,
                     value: String? = nil,
                     dot: Color? = nil,
                     chevron: Bool = true,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(colors: [color.opacity(0.22), color.opacity(0.10)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    Image(systemName: icon)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(color)
                }
                .frame(width: 32, height: 32)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(Brand.textPrimary)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.system(size: 13.5))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
                if let dot {
                    Circle().fill(dot).frame(width: 13, height: 13)
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sep: some View {
        Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 60)
    }

    // MARK: - 外观设置

    private var appearanceCard: some View {
        VStack(spacing: 0) {
            row(icon: "paintpalette.fill", color: Brand.accent,
                title: "主题设置",
                value: "\(appearanceName(appearance)) · \(AccentTheme.from(accentKey).name)",
                dot: AccentTheme.from(accentKey).color, chevron: true) {
                showThemeSettings = true
            }
            sep
            row(icon: "trash.fill", color: Brand.textSecond,
                title: "清理缓存", value: clearing ? "清理中…" : cacheText, chevron: false) {
                clearCache()
            }
            sep
            row(icon: "doc.text.magnifyingglass", color: Brand.cyan,
                title: "运行日志", value: "签名 / 打包 / 安装全过程", chevron: true) {
                InstallLogPresenter.present()
            }
        }
    }

    private var appearanceLabel: String { appearanceName(appearance) }

    private func appearanceName(_ key: String) -> String {
        switch key {
        case "light": return "浅色"
        case "dark": return "深色"
        default: return "跟随系统"
        }
    }

    // MARK: - 社区

    private var communityCard: some View {
        VStack(spacing: 0) {
            row(icon: "person.2.fill", color: Color(hex: 0x2F6BFF), title: "加入 QQ 交流群") {
                openLink(state.config?.socialQq, name: "QQ 群")
            }
            sep
            row(icon: "qrcode.viewfinder", color: Color(hex: 0x3D6BFF), title: "关注微信公众号") {
                showWechat = true
            }
            sep
            row(icon: "heart.fill", color: Brand.red, title: "友情赞助") {
                openLink(state.config?.socialReward, name: "赞助")
            }
            sep
            row(icon: "safari.fill", color: Color(hex: 0x2F6BFF), title: "艺祥签官网") {
                openLink(state.config?.siteUrl, name: "官网")
            }
        }
    }

    private func openLink(_ raw: String?, name: String) {
        guard let raw, !raw.isEmpty, let url = URL(string: raw) else {
            state.showToast(.init(text: "后台还没填「\(name)」链接，请到服务端后台系统设置里填写", isError: true))
            return
        }
        UIApplication.shared.open(url)
    }

    // MARK: - 关于

    private var aboutCard: some View {
        VStack(spacing: 0) {
            row(icon: "info.circle.fill", color: Brand.cyan, title: "关于艺祥签") {
                showAbout = true
            }
            sep
            row(icon: "arrow.triangle.2.circlepath", color: Brand.cyan,
                title: "版本更新", value: "v\(AppEnv.appVersion)") {
                checkUpdate()
            }
        }
    }

    // MARK: - 关注公众号

    private var mpName: String {
        (state.config?.wechatMpName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var wechatTipText: String {
        if !mpName.isEmpty {
            return "微信公众号：\(mpName)\n点「去关注」打开微信，公众号名会自动复制，粘贴搜索即可关注。"
        }
        return "点「去关注」打开微信客户端，在微信里搜索公众号后关注。"
    }

    private var wechatCard: some View {
        ZStack {
            Color.black.opacity(0.36)
                .ignoresSafeArea()
                .onTapGesture { showWechat = false }

            VStack(spacing: 14) {
                Text("关注公众号")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)

                if let qr = state.config?.wechatMpQr, !qr.isEmpty, let url = URL(string: qr) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable().scaledToFit()
                        case .failure:
                            Image(systemName: "qrcode")
                                .font(.system(size: 44, weight: .light))
                                .foregroundColor(Brand.textMuted)
                        default:
                            ProgressView().tint(Brand.cyan)
                        }
                    }
                    .frame(width: 148, height: 148)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Text(wechatTipText)
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textSecond)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        showWechat = false
                    } label: {
                        Text("知道了")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Brand.textSecond)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cardLight))
                    }
                    .buttonStyle(.plain)

                    Button {
                        goWechat()
                    } label: {
                        Text("去关注")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cyan))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: 310)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Brand.card))
            .shadow(color: Color.black.opacity(0.18), radius: 24, y: 10)
            .padding(.horizontal, 32)
        }
    }

    /// 「去关注」：后台配了链接就直接打开（微信内链接 / 网页都行），否则复制公众号名并拉起微信。
    private func goWechat() {
        let link = (state.config?.socialWechat ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let qr = (state.config?.wechatMpQr ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = mpName

        if !link.isEmpty, let url = URL(string: link) {
            showWechat = false
            UIApplication.shared.open(url)
            return
        }
        if !qr.isEmpty, let url = URL(string: qr) {
            saveQRCode(url)
        }
        UIPasteboard.general.string = name.isEmpty ? (state.config?.appName ?? "艺祥签") : name
        showWechat = false
        openWeixin(pasted: !name.isEmpty)
    }

    private func openWeixin(pasted: Bool) {
        guard let url = URL(string: "weixin://") else { return }
        let st = state
        UIApplication.shared.open(url) { ok in
            DispatchQueue.main.async {
                if ok {
                    st.showToast(.init(text: pasted ? "已打开微信，公众号名已复制，粘贴搜索即可关注" : "已打开微信，搜索公众号关注即可", isError: false))
                } else {
                    st.showToast(.init(text: "没有检测到微信客户端，请手动打开微信搜索公众号", isError: true))
                }
            }
        }
    }

    private func saveQRCode(_ url: URL) {
        let st = state
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let img = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                st.showToast(.init(text: "公众号二维码已存到相册，微信「扫一扫 → 相册」可直接关注", isError: false))
            }
        }
        .resume()
    }

    // MARK: - 缓存

    private func refreshCacheSize() async {
        let text = await Self.cacheSizeText()
        cacheText = text
    }

    static func cacheSizeText() async -> String {
        let bytes = await cacheBytes()
        if bytes <= 0 { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// 真正算进「缓存」的目录：Caches + tmp + 网络缓存。
    /// 之前只算了 Caches，而 App 的下载临时包、解压中间文件都落在 tmp，所以清理后数字纹丝不动。
    static func cacheBytes() async -> Int64 {
        await Task.detached(priority: .utility) { () -> Int64 in
            func folderSize(_ url: URL) -> Int64 {
                var total: Int64 = 0
                let fm = FileManager.default
                if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey], options: [], errorHandler: nil) {
                    for case let f as URL in en {
                        if let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]),
                           v.isRegularFile == true {
                            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                        }
                    }
                }
                return total
            }

            var total: Int64 = 0
            if let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                total += folderSize(dir)
            }
            total += folderSize(FileManager.default.temporaryDirectory)
            total += Int64(URLCache.shared.currentDiskUsage)
            total += Int64(URLCache.shared.currentMemoryUsage)
            return total
        }
        .value
    }

    private func clearCache() {
        guard !clearing else { return }
        if DownloadCenter.shared.jobs.contains(where: { $0.status == "下载中" }) {
            state.showToast(.init(text: "有下载任务正在进行，等下载完成后再清理", isError: true))
            return
        }
        clearing = true
        let before = cacheText
        Task {
            let fm = FileManager.default
            // 1) Caches 目录（离线接口缓存、图片缓存等）
            if let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
               let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) {
                for u in items { try? fm.removeItem(at: u) }
            }
            // 2) tmp 目录：下载中的 ipa、解压目录、签名工作目录、旧描述文件
            if let items = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil, options: []) {
                for u in items { try? fm.removeItem(at: u) }
            }
            // 3) 网络缓存 + 图标渲染内存缓存
            URLCache.shared.removeAllCachedResponses()
            IconPackRenderer.clearCache()

            await refreshCacheSize()
            clearing = false
            let after = cacheText
            if after == before || after == "0 KB" {
                state.showToast(.init(text: "缓存已清理，临时文件已清空", isError: false))
            } else {
                state.showToast(.init(text: "缓存已清理，当前占用 \(after)", isError: false))
            }
        }
    }

    // MARK: - 各弹窗

    private var aboutSheet: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        BrandIcon(size: 76)
                        Text(state.config?.appName ?? "艺祥签")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        Text("版本 \(state.config?.version?.version ?? state.appUpdate?.version ?? AppEnv.appVersion)（Build \(state.config?.version?.build ?? state.appUpdate?.build ?? AppEnv.appBuild)）")
                            .font(.system(size: 12))
                            .foregroundColor(Brand.textMuted)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 14) {
                        Text("核心功能")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Brand.textMuted)

                        ForEach(Array(aboutFeatures.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(item.color.opacity(0.14))
                                    Image(systemName: item.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(item.color)
                                }
                                .frame(width: 34, height: 34)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(Brand.textPrimary)
                                    Text(item.detail)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(Brand.textMuted)
                                        .lineSpacing(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .brandCard()

                    Text(state.config?.about ?? "艺祥签是艺祥定制（YXDZ）自研的 iOS 应用签名与分发客户端，服务端部署在你自己的宝塔服务器。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showAbout = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(large: true)
    }

    /// 关于页「核心功能」清单
    /// ⚠️ 维护约定：每发一版只要有新增/下线功能，必须同步改这里，和发布说明一起提交
    private var aboutFeatures: [(icon: String, color: Color, title: String, detail: String)] {
        [
            ("square.stack.3d.up.fill", Brand.cyan, "软件源", "浏览、搜索应用，输入解锁码解锁后直接下载安装"),
            ("checkmark.seal.fill", Brand.green, "本机签名", "导入 p12 与描述文件，在手机上完成签名并直接安装"),
            ("cloud.bolt.fill", Color(hex: 0x2F6BFF), "在线签名", "把 IPA 交给服务端签名，返回可直接安装的安装包"),
            ("checkmark.shield.fill", Color(hex: 0x3DDC97), "证书管理", "导入与管理证书、描述文件，检测有效期、可签设备数与状态"),
            ("hammer.fill", Color(hex: 0xE8574A), "开发者证书", "P8 密钥接入 Apple 开发者后台，管理证书、设备、Bundle ID 与描述文件"),
            ("iphone.gen3", Brand.cyan, "UDID 检测", "查本机或远程 UDID 的机型、序列号、系统版本与硬件参数"),
            ("paintpalette.fill", Color(hex: 0xB05CF0), "主题与图标包", "浅色/深色/跟随系统三档外观，下载中心可选多套底栏图标包"),
            ("folder.fill", Color(hex: 0x3D8BFD), "文件管理", "集中管理 IPA、证书、描述文件与下载任务，支持分享与删除"),
            ("wrench.and.screwdriver.fill", Color(hex: 0xF6A03C), "实用工具", "P12 改密、P12/SSL 签名 MobileConfig、系统信息、资讯、账户信息"),
            ("cart.fill", Color(hex: 0xF7913C), "发卡商城", "选购软件源解锁码与签名证书，下单后在线查看订单与发货内容"),
            ("square.grid.2x2.fill", Color(hex: 0x3D8BFD), "插件库 / 砸壳", "插件浏览与注入、从已安装应用提取可执行文件（开发中）")
        ]
    }

    private var appearanceSheet: some View {
        AppNavigation {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(["system", "light", "dark"], id: \.self) { key in
                        Button {
                            applyAppearance(key)
                        } label: {
                            HStack {
                                Text(appearanceName(key))
                                    .font(.system(size: 15))
                                    .foregroundColor(Brand.textPrimary)
                                Spacer()
                                if appearance == key {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(Brand.cyan)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        sep
                    }
                    Text("外观模式会影响整个 App 的字色与背景，部分自定义配色保持品牌色不变。")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("外观模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showAppearance = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(height: 330)
    }

    /// 外观模式：只写偏好值，配色由系统 trait 驱动（立即全局生效，不用手动同步）
    private func applyAppearance(_ key: String) {
        appearance = key
    }

    private var themeSheet: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("选择主题颜色")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                    Text("当前：\(AccentTheme.from(accentKey).name)")
                        .font(.system(size: 13))
                        .foregroundColor(Brand.textMuted)

                    VStack(spacing: 10) {
                        ForEach(AccentTheme.allCases) { theme in
                            Button {
                                accentKey = theme.rawValue
                            } label: {
                                HStack(spacing: 8) {
                                    Text(theme.name)
                                        .font(.system(size: 15.5, weight: .medium))
                                        .foregroundColor(theme.color)
                                    if accentKey == theme.rawValue {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(theme.color)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 15)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                                        .fill(Brand.cardLight)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                                .stroke(accentKey == theme.rawValue ? theme.color.opacity(0.55) : Brand.stroke, lineWidth: 1)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("主题颜色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showTheme = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(large: true)
    }

    private var launchSheet: some View {
        AppNavigation {
            VStack(alignment: .leading, spacing: 14) {
                Text("当前启动图")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text("App 使用内置的「艺祥签」品牌启动图（深底金印），暂时不支持替换成自定义图片。后续版本会支持从相册选择启动图并本地缓存。")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(4)
                Spacer()
            }
            .padding(20)
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("启动图设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showLaunch = false }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(height: 300)
    }

    // MARK: - 动作

    private func checkUpdate() {
        Task {
            await state.checkAppUpdate()
            if state.appUpdate == nil {
                state.showToast(.init(text: "已是最新版本 v\(AppEnv.appVersion)", isError: false))
            } else {
                state.updatePostponed = false
            }
        }
    }
}

// MARK: - 设置页

struct SettingsSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppNavigation {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionCard(title: "连接状态") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(state.isOffline ? Brand.orange : Brand.green)
                                    .frame(width: 8, height: 8)
                                Text(state.isOffline ? "离线，当前使用本地缓存" : "在线，服务正常")
                                    .font(.system(size: 12))
                                    .foregroundColor(Brand.textSecond)
                            }
                        }
                    }

                    SectionCard(title: "关于") {
                        VStack(alignment: .leading, spacing: 8) {
                            InfoRow(label: "客户端", value: "艺祥签 \(state.config?.version?.version ?? state.appUpdate?.version ?? AppEnv.appVersion) (\(state.config?.version?.build ?? state.appUpdate?.build ?? AppEnv.appBuild))", mono: true)
                            InfoRow(label: "品牌", value: "艺祥定制 YXDZ")
                            Text(state.config?.about ?? "")
                                .font(.system(size: 11))
                                .foregroundColor(Brand.textMuted)
                                .lineSpacing(3)
                        }
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
    }
}

// MARK: - 账号注册 / 登录

@MainActor
struct AccountView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mode = 0
    @State private var username = ""
    @State private var password = ""
    @State private var qqEmail = ""
    @State private var emailCode = ""
    @State private var mailOn = false
    @State private var errorText: String?
    @State private var loading = false

    private var isRegister: Bool { mode == 0 }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    modeBar
                    fields
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(Brand.red)
                            .lineSpacing(2)
                    }
                    PrimaryButton(title: loading ? "请稍候…" : (isRegister ? "注册并登录" : "登录"),
                                  systemImage: isRegister ? "person.crop.circle.badge.plus" : "person.crop.circle.fill",
                                  enabled: !loading,
                                  loading: loading) {
                        submit()
                    }
                    Text(isRegister
                         ? "注册后才能获取本机 UDID 和使用签名。账号用于登录本平台，QQ 邮箱用于找回账号。"
                         : "登录后会把当前设备绑定到这个账号，换机后需要重新获取 UDID。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle(isRegister ? "注册账号" : "登录账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        state.showAuth = false
                        dismiss()
                    }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(large: true)
        .onAppear {
            let reason = state.authReason
            if !reason.isEmpty {
                errorText = reason
            }
        }
        .task { mailOn = await state.mailEnabled() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Brand.gradient)
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 4) {
                Text("艺祥账号")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Brand.textPrimary)
                Text("注册后获取 UDID · 签名 · 同步设备")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textSecond)
            }
            Spacer()
        }
    }

    private var modeBar: some View {
        HStack(spacing: 0) {
            modeButton("注册", index: 0)
            modeButton("登录", index: 1)
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Brand.cardLight)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        )
    }

    private func modeButton(_ title: String, index: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) {
                mode = index
                errorText = nil
            }
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: mode == index ? .semibold : .regular))
                .foregroundColor(mode == index ? .white : Brand.textSecond)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(mode == index ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.clear))
                )
        }
        .buttonStyle(.plain)
    }

    private var fields: some View {
        VStack(spacing: 12) {
            inputField(icon: "person.fill", placeholder: "账号（3-20 位字母、数字或下划线）", text: $username, secure: false)
            inputField(icon: "lock.fill", placeholder: "密码（6-32 位）", text: $password, secure: true)
            if isRegister {
                inputField(icon: "envelope.fill", placeholder: "QQ 邮箱（例如 123456@qq.com）", text: $qqEmail, secure: false, keyboard: .emailAddress)
                if mailOn {
                    EmailCodeRow(email: qqEmail, scene: "register", code: $emailCode)
                }
            }
        }
    }

    private func inputField(icon: String, placeholder: String, text: Binding<String>, secure: Bool, keyboard: UIKeyboardType = .default) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Brand.textMuted)
                .frame(width: 20)
            if secure {
                SecureField(placeholder, text: text)
                    .font(.system(size: 13.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                TextField(placeholder, text: text)
                    .font(.system(size: 13.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(keyboard)
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Brand.cardLight)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        )
    }

    private func submit() {
        errorText = nil
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = qqEmail.trimmingCharacters(in: .whitespacesAndNewlines)

        if isRegister {
            guard name.range(of: #"^[A-Za-z0-9_]{3,20}$"#, options: .regularExpression) != nil else {
                errorText = "账号需为 3-20 位字母、数字或下划线"
                return
            }
            guard password.count >= 6, password.count <= 32 else {
                errorText = "密码长度需为 6-32 位"
                return
            }
            guard mail.range(of: #"^[0-9A-Za-z._%+\-]+@(qq\.com|foxmail\.com)$"#, options: .regularExpression) != nil else {
                errorText = "请填写正确的 QQ 邮箱"
                return
            }
            if mailOn && emailCode.trimmingCharacters(in: .whitespaces).count != 6 {
                errorText = "请先获取并填写 6 位邮箱验证码"
                return
            }
        } else {
            guard !name.isEmpty, !password.isEmpty else {
                errorText = "请输入账号和密码"
                return
            }
        }

        loading = true
        Task {
            do {
                if isRegister {
                    _ = try await state.registerAccount(username: name, password: password, qqEmail: mail,
                                                        emailCode: emailCode.trimmingCharacters(in: .whitespaces))
                } else {
                    _ = try await state.loginAccount(username: name, password: password)
                }
                let action = state.authAction
                state.showAuth = false
                state.authAction = ""
                state.authReason = ""
                dismiss()
                if action == "udid" {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    state.openUdidInstallPage()
                }
            } catch {
                errorText = error.localizedDescription
            }
            loading = false
        }
    }
}



// MARK: - 邮箱验证码输入行（注册 / 换绑共用）

struct EmailCodeRow: View {
    let email: String
    let scene: String
    @Binding var code: String

    @EnvironmentObject private var state: AppState
    @State private var left = 0
    @State private var sending = false
    @State private var tip: String?
    @State private var tipBad = false

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var mailOK: Bool {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: #"^[0-9A-Za-z._%+\-]+@(qq\.com|foxmail\.com)$"#, options: .regularExpression) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "number.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.textMuted)
                        .frame(width: 20)
                    TextField("6 位邮箱验证码", text: $code)
                        .font(.system(size: 13.5))
                        .keyboardType(.numberPad)
                }
                .padding(.horizontal, 13)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.cardLight)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                )

                Button {
                    send()
                } label: {
                    Text(left > 0 ? "\(left)s" : (sending ? "发送中" : "获取验证码"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 92, height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(canSend ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.cardLight))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            if let tip {
                Text(tip)
                    .font(.system(size: 11))
                    .foregroundColor(tipBad ? Brand.red : Brand.textMuted)
                    .lineSpacing(2)
            }
        }
        .onReceive(tick) { _ in
            if left > 0 { left -= 1 }
        }
    }

    private var canSend: Bool { mailOK && left == 0 && !sending }

    private func send() {
        guard canSend else { return }
        sending = true
        tip = nil
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let msg = try await state.sendEmailCode(mail, scene: scene)
                tip = msg
                tipBad = false
                left = 60
            } catch {
                tip = error.localizedDescription
                tipBad = true
            }
            sending = false
        }
    }
}

// MARK: - 账号资料（改账号名 / 换绑 QQ 邮箱）

struct AccountEditView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var email = ""
    @State private var emailCode = ""
    @State private var mailOn = false
    @State private var busy = false
    @State private var errorText: String?

    private var emailChanged: Bool {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            != (state.user?.qqEmail ?? "").lowercased()
    }

    private var hasChange: Bool {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return (u != (state.user?.username ?? "")) || (m != (state.user?.qqEmail ?? ""))
    }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("账号资料")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        Text("账号名用于登录，QQ 邮箱用于找回账号。修改后立即生效。")
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textMuted)
                    }
                    .brandCard(padding: 14)

                    VStack(alignment: .leading, spacing: 12) {
                        field(title: "账号名", placeholder: "3-20 位字母、数字或下划线", text: $username, keyboard: .default)
                        field(title: "QQ 邮箱", placeholder: "例如 123456@qq.com", text: $email, keyboard: .emailAddress)
                        if mailOn && emailChanged {
                            EmailCodeRow(email: email, scene: "rebind", code: $emailCode)
                            Text("账号名可以随时改；换邮箱要先收验证码，验证通过才会生效。")
                                .font(.system(size: 11))
                                .foregroundColor(Brand.textMuted)
                                .lineSpacing(3)
                        }
                    }
                    .brandCard(padding: 14)

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(Brand.red)
                    }

                    PrimaryButton(
                        title: busy ? "保存中…" : "保存修改",
                        systemImage: "checkmark.circle.fill",
                        enabled: hasChange && !busy,
                        loading: busy
                    ) {
                        save()
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("账号资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .onAppear {
            username = state.user?.username ?? ""
            email = state.user?.qqEmail ?? ""
        }
        .task { mailOn = await state.mailEnabled() }
    }

    private func field(title: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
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
    }

    private func save() {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, !(name.count >= 3 && name.count <= 20) {
            errorText = "账号需为 3-20 位字母、数字或下划线"
            return
        }
        if !mail.isEmpty, !mail.contains("@") {
            errorText = "请填写正确的 QQ 邮箱"
            return
        }
        if mailOn && emailChanged && emailCode.trimmingCharacters(in: .whitespaces).count != 6 {
            errorText = "换绑邮箱需要填写 6 位邮箱验证码"
            return
        }
        errorText = nil
        busy = true
        Task {
            do {
                _ = try await state.updateAccount(username: name, qqEmail: mail,
                                                  emailCode: emailCode.trimmingCharacters(in: .whitespaces))
                state.showToast(.init(text: "账号资料已保存", isError: false))
                busy = false
                dismiss()
            } catch {
                busy = false
                errorText = error.localizedDescription
            }
        }
    }
}