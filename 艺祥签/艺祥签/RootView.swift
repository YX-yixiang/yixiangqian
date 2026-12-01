//
//  RootView.swift
//  艺祥签
//

import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @State private var tab: Tab = .source
    @StateObject private var palette = Palette.shared
    @AppStorage("yxq.appearance") private var appearance = "system"
    @AppStorage("yxq.accent") private var accentKey = "default"
    @AppStorage("yxq.launch") private var launchKey = "brand"
    @AppStorage("yxq.surface") private var surface = "standard"
    @AppStorage("yxq.tabicon.style") private var tabIconStyle = "filled"
    @AppStorage("yxq.tabbar.version") private var tabBarVersion = 0
    @AppStorage("yxq.agreement.accepted") private var agreementAccepted = false
    /// 冷启动时先盖一层启动画面，约 1 秒后淡出
    @State private var showLaunchCover = true

    enum Tab: Hashable {
        case home, source, files, sign, me
    }

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            TabView(selection: $tab) {
                SourceView()
                    .tabItem { Label { Text("软件源") } icon: { tabIcon(0, filled: "tray.full.fill", outline: "tray") } }
                    .tag(Tab.source)

                SignView()
                    .tabItem { Label { Text("应用") } icon: { tabIcon(1, filled: "square.stack.3d.up.fill", outline: "square.stack.3d.up") } }
                    .tag(Tab.sign)

                FilesView()
                    .tabItem { Label { Text("文件") } icon: { tabIcon(2, filled: "folder.fill", outline: "folder") } }
                    .tag(Tab.files)

                ToolsView()
                    .tabItem { Label { Text("工具") } icon: { tabIcon(3, filled: "wrench.and.screwdriver.fill", outline: "wrench.and.screwdriver") } }
                    .tag(Tab.home)

                MeView()
                    .tabItem { Label { Text("我的") } icon: { tabIcon(4, filled: "person.crop.circle.fill", outline: "person.crop.circle") } }
                    .tag(Tab.me)
            }
            .tint(Brand.accent)
            .environment(\.yxqGlass, surface == "glass")
            .id("tab-\(surface)-\(tabIconStyle)-\(tabBarVersion)")
        }
        .preferredColorScheme(appearance == "light" ? .light : (appearance == "dark" ? .dark : nil))
        .onAppear {
            palette.setAccent(accentKey)
            guard showLaunchCover else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                withAnimation(.easeOut(duration: 0.35)) { showLaunchCover = false }
            }
        }
        .onChange(of: accentKey) { _ in palette.setAccent(accentKey) }
        .overlay {
            if showLaunchCover {
                LaunchCoverView(style: LaunchStyle(rawValue: launchKey) ?? .brand,
                                custom: LaunchCoverStore.image())
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .zIndex(3)
            }
        }
        .overlay {
            if let update = state.appUpdate {
                UpdatePromptView(update: update)
                    .environmentObject(state)
            }
        }
        .overlay {
            if let b = state.blacklist, b.blocked {
                BlacklistBlockView(result: b) {
                    Task { await state.refreshBlacklist() }
                }
            }
        }
        .overlay {
            if !agreementAccepted {
                AgreementView {
                    agreementAccepted = true
                }
            }
        }
        .sheet(isPresented: $state.showAuth) {
            AccountView().environmentObject(state)
        }
        .task { await state.refreshBlacklist() }
        .onReceive(NotificationCenter.default.publisher(for: .yxqUdidUpdated)) { note in
            Task { await state.refreshBlacklist() }
            if let udid = note.object as? String {
                Task { await state.syncUdid(udid) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await state.refreshBlacklist() }
        }
        .animation(.easeInOut(duration: 0.22), value: state.appUpdate?.id)
        .onReceive(NotificationCenter.default.publisher(for: .yxqInstallFallback)) { _ in
            state.showToast(.init(text: "已复制安装链接，请在 Safari 中粘贴打开", isError: false))
        }
    }

    // 离线状态在后台静默处理，不再显示顶部离线弹窗

    /// 底栏图标：优先用自定义图片，否则用系统图标（实心 / 线框）
    @ViewBuilder
    private func tabIcon(_ index: Int, filled: String, outline: String) -> some View {
        if let image = TabBarIconStore.image(index) {
            Image(uiImage: image)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: TabBarIconStore.displaySide, height: TabBarIconStore.displaySide)
        } else {
            Image(systemName: tabIconStyle == "outline" ? outline : filled)
        }
    }
}

// 首次启动阅读确认
struct AgreementView: View {
    let onAccept: () -> Void

    private let sections: [(String, String)] = [
        ("一、服务说明",
         "艺祥签是一款 iOS 本地签名与软件源浏览工具，用于自有应用、已获授权应用的测试、签名与安装。本应用不提供、不推荐也不鼓励任何盗版、破解或未经授权的应用内容。"),
        ("二、合法使用",
         "你应确保导入、签名、安装的 IPA 与插件均拥有合法授权，仅用于本人设备或已获授权设备的测试与使用。不得利用本应用从事侵犯知识产权、传播恶意软件、绕过平台安全机制或其他违法违规行为。"),
        ("三、第三方软件源",
         "软件源由你自行添加，应用列表、大小、分类、UDID 是否已解锁等状态均由对应软件源决定并下发，本应用仅做展示，不对第三方源的内容、安全性、可用性作任何保证。请只添加你信任的软件源。"),
        ("四、证书与密码",
         "证书、描述文件和 P12 密码由你自行提供并保管。除「修改 P12 密码」会在服务端内存中完成一次转换外，本应用不会上传或保存你的签名密码；请妥善保管证书，避免泄露。"),
        ("五、本地数据",
         "导入的 IPA、已签名产物、插件和下载记录保存在本机。删除应用、删除文件或清理数据后无法恢复，请在操作前自行备份重要文件。"),
        ("六、风险与免责",
         "签名、安装、描述文件、设备授权及第三方源均存在一定风险，可能导致安装失败、应用闪退、证书失效或设备数据异常。你应自行评估并承担使用风险；因违反法律法规或不当使用产生的后果由你自行承担。"),
        ("七、协议更新",
         "本协议可能随功能调整而更新。继续使用即视为接受更新后的内容；如不同意，请停止使用并卸载本应用。")
    ]

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    BrandIcon(size: 58)
                    Text("欢迎使用艺祥签")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(Brand.textPrimary)
                    Text("使用前请阅读并同意以下条款")
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.textMuted)
                }
                .padding(.top, 34)
                .padding(.bottom, 18)

                ScrollView(showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(item.0)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Brand.textPrimary)
                                Text(item.1)
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Brand.textSecond)
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Text("点击下方按钮即表示你已阅读、理解并同意《用户协议》和《免责声明》。")
                            .font(.system(size: 11.5))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(3)
                            .padding(.top, 2)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Brand.card)
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }

                VStack(spacing: 10) {
                    Button(action: onAccept) {
                        Text("同意并继续")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Brand.gradient)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        exit(0)
                    } label: {
                        Text("不同意，退出应用")
                            .font(.system(size: 12.5))
                            .foregroundColor(Brand.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .background(Brand.background.opacity(0.94))
            }
        }
    }
}


// 统一页面背景与标题
struct ScreenBackground<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()
            content
        }
    }
}

// 设备被拉黑后的全屏提示
struct BlacklistBlockView: View {
    let result: BlacklistResult
    let onRetry: () -> Void

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(Brand.red.opacity(0.14)).frame(width: 92, height: 92)
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundColor(Brand.red)
                }
                Text("您的设备已被限制")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Brand.textPrimary)
                Text(result.status == "global" ? "全局拉黑" : "渠道拉黑")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Brand.textSecond)
                if !result.reason.isEmpty {
                    Text(result.reason)
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 34)
                }
                if result.count > 1 {
                    Text("共 \(result.count) 个渠道命中")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)
                }
                VStack(spacing: 12) {
                    Button(action: onRetry) {
                        Text("重新验证")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.green))
                    }
                    Button {
                        exit(0)
                    } label: {
                        Text("退出应用")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.green.opacity(0.82)))
                    }
                }
                .padding(.horizontal, 34)
                .padding(.top, 10)
                Text("如认为误判，请联系客服处理")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
            }
            .padding(26)
        }
    }
}
