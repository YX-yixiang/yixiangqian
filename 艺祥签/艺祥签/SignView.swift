//
//  SignView.swift
//  艺祥签
//

import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 应用（未签名 / 已签名 / 插件）

@MainActor
struct SignView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var pending = PendingAppStore.shared
    @ObservedObject private var plugins = PluginStore.shared
    @ObservedObject private var palette = Palette.shared

    @State private var seg = 0
    @State private var editing = false
    @State private var selection = Set<String>()
    @State private var signingApp: PendingApp?
    @State private var infoApp: PendingApp?
    @State private var localSigned: [SignedItem] = []
    @State private var signedInfo: SignedItem?
    @State private var pendingDelete: URL?

    private var signedTasks: [TaskItem] { state.tasks.filter { $0.status == "success" } }

    var body: some View {
        AppNavigation {
            VStack(spacing: 0) {
                topBar
                segmentBar
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        switch seg {
                        case 0: unsignedList
                        case 1: signedList
                        default: pluginList
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 30)
                    .animation(nil, value: seg)
                    .transaction { $0.animation = nil }
                }
                .refreshable { await state.refreshTasks() }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(item: $signingApp) { app in
                SignOptionsSheet(app: app, pending: pending)
                    .environmentObject(state)
            }
            .sheet(item: $infoApp) { app in
                PendingAppInfoSheet(app: app)
                    .environmentObject(state)
            }
            .sheet(item: $signedInfo) { item in
                SignedItemInfoSheet(item: item)
                    .environmentObject(state)
            }
            .task {
                if state.tasks.isEmpty { await state.refreshTasks() }
                refreshLocalSigned()
                await pending.enrichMissing()
            }
            .onReceive(NotificationCenter.default.publisher(for: .yxqSignedChanged)) { _ in
                refreshLocalSigned()
            }
        }
    }

    private func refreshLocalSigned() {
        Task {
            let urls = FileInbox.listSigned()
            let items = await Task.detached(priority: .userInitiated) {
                urls.map { LocalSigner.signedItem($0) }
            }.value
            localSigned = items
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack {
            Button {
                withAnimation { editing.toggle(); selection.removeAll() }
            } label: {
                Text(editing ? "完成" : "编辑")
                    .font(.system(size: 13.5, weight: .medium))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.stroke, lineWidth: 1)))
                    .foregroundColor(Brand.textPrimary)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("应用")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Brand.textPrimary)

            Spacer()

            HStack(spacing: 8) {
                Button {
                    toggleAll()
                } label: {
                    Text("全选")
                        .font(.system(size: 13))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.stroke, lineWidth: 1)))
                        .foregroundColor(editing ? Brand.textPrimary : Brand.textMuted)
                }
                .buttonStyle(.plain)
                .disabled(!editing)

                Button {
                    deleteSelected()
                } label: {
                    Text("删除")
                        .font(.system(size: 13))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.stroke, lineWidth: 1)))
                        .foregroundColor(selection.isEmpty ? Brand.textMuted : Brand.red)
                }
                .buttonStyle(.plain)
                .disabled(selection.isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var segmentBar: some View {
        HStack(spacing: 0) {
            ForEach(Array(["未签名", "已签名", "插件"].enumerated()), id: \.offset) { idx, title in
                let active = idx == seg
                Button {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        seg = idx
                        selection.removeAll()
                    }
                } label: {
                    Text(title)
                        .font(.system(size: 13, weight: active ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(active ? Brand.card : Color.clear)
                        )
                        .foregroundColor(active ? Brand.textPrimary : Brand.textSecond)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            Capsule().fill(Brand.cardLight.opacity(0.9))
                .overlay(Capsule().stroke(Brand.stroke, lineWidth: 1))
        )
        .padding(.horizontal, 18)
    }

    // MARK: 未签名

    @ViewBuilder
    private var unsignedList: some View {
        HStack(spacing: 10) {
            if editing && !pending.items.isEmpty {
                Text("已选 \(selection.count) 个")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
            }
            Spacer()
            Button { FilePickerCoordinator.present { importIPA($0) } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.down")
                    Text("导入 IPA").font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(Brand.blue.opacity(0.22)))
                .foregroundColor(Brand.cyan)
            }
            .buttonStyle(.plain)
        }

        if pending.items.isEmpty {
            EmptyStateView(icon: "shippingbox", title: "暂无数据",
                           subtitle: "在「软件源」里点应用 → 下载到应用，或直接导入本地 IPA")
        } else {
            ForEach(pending.items) { app in
                pendingRow(app)
            }
        }
    }

    private func beginSign(_ app: PendingApp) {
        guard state.isRegistered else {
            state.requestAuth(reason: "签名前必须先注册账号并获取 UDID")
            return
        }
        guard !state.currentUdid.isEmpty else {
            state.showToast(.init(text: "请先在「我的」获取本机 UDID 后再签名", isError: true))
            return
        }
        signingApp = app
    }

    private func pendingRow(_ app: PendingApp) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if editing {
                Image(systemName: selection.contains(app.id) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(selection.contains(app.id) ? Brand.cyan : Brand.textMuted)
                    .onTapGesture { toggle(app.id) }
            }
            PendingIconBadge(app: app, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary).lineLimit(1)
                Text("v\(app.version) · \(sizeTextOf(app.size))")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textSecond)
                Text(app.bundleId)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(Brand.textMuted).lineLimit(1)
                Text("加入于 \(app.addedAt)").font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
            }
            Spacer(minLength: 0)
            if editing {
                Button { pending.remove(app) } label: {
                    Image(systemName: "trash").foregroundColor(Brand.red)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    Button("查看信息") { infoApp = app }
                    Button("签名") { beginSign(app) }
                    Button("直接安装（不重签）") { installAsIs(pending.url(for: app)) }
                    Button("删除", role: .destructive) { pending.remove(app) }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundColor(Brand.textMuted)
                        .frame(width: 26, height: 26)
                }
                Button { installAsIs(pending.url(for: app)) } label: {
                    Text("直装")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().stroke(Brand.green.opacity(0.85), lineWidth: 1))
                        .foregroundColor(Brand.green)
                }
                .buttonStyle(.plain)
                Button { beginSign(app) } label: {
                    Text("签名")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Brand.gradient))
                        .foregroundColor(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !editing { infoApp = app } }
        .brandCard(radius: 16, padding: 12)
        .swipeToDelete {
            guard !editing else { return }
            pending.remove(app)
        }
    }

    // MARK: 已签名

    @ViewBuilder
    private var signedList: some View {
        if localSigned.isEmpty && signedTasks.isEmpty {
            EmptyStateView(icon: "checkmark.seal", title: "暂无数据", subtitle: "签名成功的应用会出现在这里，可直接安装")
        } else {
            ForEach(localSigned) { item in
                signedFileRow(item)
            }
            ForEach(signedTasks) { task in
                signedRow(task)
            }
        }
    }

    /// 本机签名产物（Documents/Signed）
    private func signedFileRow(_ item: SignedItem) -> some View {
        let size = FileInbox.size(of: item.url)
        let card = HStack(alignment: .top, spacing: 12) {
            LocalImageBadge(path: item.iconPath, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary).lineLimit(1)
                Text("v\(item.version) · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))")
                    .font(.system(size: 11.5)).foregroundColor(Brand.textSecond)
                Text(FileInbox.dateText(of: item.url)).font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
            }
            Spacer(minLength: 0)
            if !item.modifyOnly {
                Button {
                    installFile(item.url, meta: (name: item.name, bundleId: item.bundleId, version: item.version))
                } label: {
                    Text("安装")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Brand.green.opacity(0.85)))
                        .foregroundColor(Color(hex: 0x08131F))
                }
                .buttonStyle(.plain)
            }
            Menu {
                Button("查看信息") { signedInfo = item }
                Button("直接安装（不重签）") { installAsIs(item.url) }
                Button("分享 / 导出") { shareFile(item.url) }
                Button("删除", role: .destructive) { pendingDelete = item.url }
            } label: {
                Image(systemName: "ellipsis").foregroundColor(Brand.textMuted).frame(width: 26, height: 26)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { signedInfo = item }
        .brandCard(radius: 16, padding: 12)
        .alert("删除这个包？", isPresented: Binding(
            get: { pendingDelete == item.url },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("删除", role: .destructive) { deleteFile(item.url) }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
        .swipeToDelete { deleteFile(item.url) }
        return card
    }

    /// 直接安装：原包一个字不动、不重签，直接递给系统。
    /// 用来分离「签名输出的问题」和「安装链路 / 设备环境的问题」——
    /// 别家工具签好能装的包，用这条路过一遍就知道锅在哪边。
    private func installAsIs(_ url: URL) {
        let info = LocalSigner.bundleInfo(url)
        let bid = info.bundleId.isEmpty ? "com.yxqsign.signed" : info.bundleId
        let title = info.name.isEmpty ? url.deletingPathExtension().lastPathComponent : info.name
        InstallLog.shared.add("直接安装（不重签）：\(url.lastPathComponent) · 包 id=\(bid) · \(LocalSigner.isSigned(url) ? "包内已有签名" : "包内没有签名")")
        state.showToast(.init(text: "正在直接安装原包，不重签…", isError: false))
        installLocally(url, name: title, bundleId: bid, version: info.version)
    }

    private func installFile(_ url: URL, meta: (name: String, bundleId: String, version: String)) {
        var bid = meta.bundleId
        var ver = meta.version
        var title = meta.name
        if bid.isEmpty {
            let info = LocalSigner.bundleInfo(url)
            bid = info.bundleId
            ver = info.version
            title = info.name
        }
        // 装之前一律用本机证书重签一遍：
        // 1) 没签名的裸包系统取完会直接删图标；2) 别人的证书签的包，本机没有那台设备的授权照样装不上；
        // 3) Bundle ID 带 emoji / 中文（抖音改版包常见）也必须洗成合法字符。别的签名工具也是「先签再装」。
        let badBundleId = !bid.isEmpty && LocalSigner.sanitizeBundleId(bid) != bid
        if badBundleId { InstallLog.shared.add("Bundle ID 不合法（\(bid)），重签时会被洗成合法值") }
        let preferCert = state.selectedCertId.flatMap { id in LocalCertStore.shared.items.first { $0.id == id } }
        if let cert = preferCert ?? LocalCertStore.shared.items.first {
            // 描述文件里的设备白名单必须包含本机 UDID，否则签得再干净系统也不会装
            var udidLine = "白名单 \(cert.deviceCount) 台"
            var mineMissing = false
            if let prof = try? LocalCertStore.parseProvision(URL(fileURLWithPath: cert.provResolved)) {
                if prof.allDevices || prof.deviceList.isEmpty {
                    udidLine = "企业证书，不限设备"
                } else {
                    let mine = state.currentUdid
                    let has = !mine.isEmpty && prof.deviceList.contains { $0.caseInsensitiveCompare(mine) == .orderedSame }
                    udidLine = "白名单 \(prof.deviceList.count) 台，本机\(has ? "在名单内" : "不在名单内")"
                    mineMissing = !has
                }
            }
            InstallLog.shared.add("安装前重签：\(cert.name) · team \(cert.teamId) · \(udidLine)")
            if mineMissing {
                InstallLog.shared.add("警告：这张证书的描述文件没有本机 UDID，系统会装完直接删图标，请换一张含本机 UDID 的 Ad Hoc / 开发证书")
                state.showToast(.init(text: "这张证书没授权本机 UDID，装了也起不来，建议换证书", isError: true))
            }
            state.showToast(.init(text: "正在用证书重签后安装，别退出 App…", isError: false))
            Task {
                do {
                    let r = try await LocalSigner.shared.sign(ipa: url, cert: cert, options: SignOptions())
                    NotificationCenter.default.post(name: .yxqSignedChanged, object: nil)
                    installLocally(r.ipa, name: r.name, bundleId: r.bundleId, version: r.version)
                } catch {
                    state.showToast(.init(text: error.localizedDescription, isError: true))
                    InstallLog.shared.add("安装前重签失败：\(error.localizedDescription)")
                    InstallLogPresenter.showNow()
                }
            }
            return
        }
        InstallLog.shared.add("本机没有证书，直接递原包安装")
        installLocally(url, name: title, bundleId: bid.isEmpty ? "com.yxqsign.signed" : bid, version: ver)
    }

    /// 安装全程在本机完成：App 内起临时 HTTP 服务，系统安装器直接从这里取包，不经过任何服务器。
    /// 先给局域网地址（部分系统版本拒绝 127.0.0.1 的 manifest），失败再退回回环地址。
    private func installLocally(_ url: URL, name: String, bundleId: String, version: String) {
        DeviceInstaller.shared.install(ipa: url, bundleId: bundleId, version: version, title: name) { outcome in
            switch outcome {
            case .started:
                state.showToast(.init(text: "已交给系统安装，回桌面看进度即可", isError: false))
            case .ota(let links):
                InstallHelper.install(links, fallback: nil)
            case .needCA:
            DeviceInstaller.presentTrustGuide()
            case .failed(let reason):
                state.showToast(.init(text: "安装没起来（\(reason)），可到「文件 → 已签名的 IPA」分享安装", isError: true))
            }
        }
    }

    private func shareFile(_ url: URL) {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let win = scene.windows.first(where: { $0.isKeyWindow }),
              let root = win.rootViewController else { return }
        root.present(vc, animated: true)
    }

    private func deleteFile(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension("json"))
        pendingDelete = nil
        refreshLocalSigned()
        state.showToast(.init(text: "已删除", isError: false))
    }

    private func signedRow(_ task: TaskItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if editing {
                Image(systemName: selection.contains("t\(task.taskId)") ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(selection.contains("t\(task.taskId)") ? Brand.cyan : Brand.textMuted)
                    .onTapGesture { toggle("t\(task.taskId)") }
                    .padding(.top, 14)
            }
            AppIconBadge(urlString: nil, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(task.name ?? "未命名").font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary).lineLimit(1)
                Text("v\(task.version ?? "1.0") · \(task.sizeText ?? "")")
                    .font(.system(size: 11.5)).foregroundColor(Brand.textSecond)
                Text(shortDate(task.createdAt)).font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
            }
            Spacer(minLength: 0)
            if !editing, let url = task.installUrl {
                Button {
                    InstallHelper.install(url, fallback: task.plistUrl)
                } label: {
                    Text("安装")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Brand.green.opacity(0.85)))
                        .foregroundColor(Color(hex: 0x08131F))
                }
                .buttonStyle(.plain)
            }
            Menu {
                if let plist = task.plistUrl {
                    Button("复制安装链接") {
                        InstallHelper.copy(plist)
                    }
                }
                Button("删除记录", role: .destructive) {
                    Task { await state.deleteTask(task.taskId) }
                }
            } label: {
                Image(systemName: "ellipsis").foregroundColor(Brand.textMuted).frame(width: 26, height: 26)
            }
        }
        .brandCard(radius: 16, padding: 12)
        .swipeToDelete {
            Task { await state.deleteTask(task.taskId) }
        }
    }

    // MARK: 插件

    @ViewBuilder
    private var pluginList: some View {
        HStack(spacing: 10) {
            Text("dylib / deb 插件，随签名一起注入（当前仅本地保存）")
                .font(.system(size: 11))
                .foregroundColor(Brand.textMuted)
            Spacer()
            Button { FilePickerCoordinator.present { importPlugin($0) } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                    Text("上传插件").font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(Brand.blue.opacity(0.22)))
                .foregroundColor(Brand.cyan)
            }
            .buttonStyle(.plain)
        }

        if plugins.items.isEmpty {
            EmptyStateView(icon: "folder", title: "暂无数据", subtitle: "点右上「上传插件」选择 .dylib / .deb 文件")
        } else {
            ForEach(plugins.items) { p in
                HStack(alignment: .top, spacing: 12) {
                    if editing {
                        Image(systemName: selection.contains(p.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18))
                            .foregroundColor(selection.contains(p.id) ? Brand.cyan : Brand.textMuted)
                    }
                    Image(systemName: "puzzlepiece.extension.fill")
                        .font(.system(size: 20))
                        .foregroundColor(Brand.cyan)
                        .frame(width: 52, height: 52)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Brand.cardLight))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.name).font(.system(size: 14, weight: .medium))
                            .foregroundColor(Brand.textPrimary).lineLimit(1)
                        Text(sizeTextOf(p.size)).font(.system(size: 11)).foregroundColor(Brand.textSecond)
                        Text("加入于 \(p.addedAt)").font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
                    }
                    Spacer(minLength: 0)
                    if editing {
                        Button { plugins.remove(p) } label: {
                            Image(systemName: "trash").foregroundColor(Brand.red).frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .brandCard(radius: 16, padding: 12)
                .swipeToDelete {
                    guard !editing else { return }
                    plugins.remove(p)
                }
            }
        }
    }

    // MARK: 逻辑

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func toggleAll() {
        let all: [String]
        switch seg {
        case 0: all = pending.items.map { $0.id }
        case 1: all = signedTasks.map { "t\($0.taskId)" }
        default: all = plugins.items.map { $0.id }
        }
        selection = selection.count == all.count ? [] : Set(all)
    }

    private func deleteSelected() {
        guard !selection.isEmpty else { return }
        switch seg {
        case 0:
            for app in pending.items where selection.contains(app.id) { pending.remove(app) }
        case 1:
            for task in signedTasks where selection.contains("t\(task.taskId)") {
                Task { await state.deleteTask(task.taskId) }
            }
        default:
            for p in plugins.items where selection.contains(p.id) { plugins.remove(p) }
        }
        selection.removeAll()
        editing = false
    }

    private func importIPA(_ url: URL?) {
        guard let url else { return }
        guard url.pathExtension.lowercased() == "ipa" else {
            state.showToast(.init(text: "请选择 .ipa 文件", isError: true))
            return
        }
        do {
            let staged = try FileInbox.stage(url)
            let size = FileInbox.size(of: staged)
            try pending.add(fileURL: staged, name: url.deletingPathExtension().lastPathComponent,
                            bundleId: "", version: "1.0", size: size, icon: "", origin: "local")
            try? FileManager.default.removeItem(at: staged)
            state.showToast(.init(text: "已加入未签名，点「签名」开始", isError: false))
        } catch {
            state.showToast(.init(text: "导入失败：\(error.localizedDescription)", isError: true))
        }
    }

    private func importPlugin(_ url: URL?) {
        guard let url else { return }
        do {
            let staged = try FileInbox.stage(url)
            try plugins.add(fileURL: staged)
            try? FileManager.default.removeItem(at: staged)
            state.showToast(.init(text: "插件已保存到本地", isError: false))
        } catch {
            state.showToast(.init(text: "导入失败：\(error.localizedDescription)", isError: true))
        }
    }
}


// MARK: - 签名选项（本地 zsign）

@MainActor
struct SignOptionsSheet: View {
    @EnvironmentObject private var state: AppState
    let app: PendingApp
    @ObservedObject var pending: PendingAppStore
    @ObservedObject private var certs = LocalCertStore.shared
    @ObservedObject private var udidFetcher = UdidFetcher.shared
    @Environment(\.dismiss) private var dismiss

    @State private var certId: String?
    @State private var opt = SignOptions()
    @State private var working = false
    @State private var finished: LocalSignResult?
    @State private var errorText: String?
    @State private var showImport = false
    @State private var pluginTab = 0
    @State private var nativePlugins: [BundlePlugin] = []
    @State private var injectedDylibs: [BundlePlugin] = []
    @State private var scanningNative = false
    @State private var nativeLoadedFor: String?
    @State private var nativeError: String?
    @State private var mainRPaths: [String] = []
    @State private var showInjectSettings = false
    @State private var showPluginPicker = false
    @State private var expandInject = false
    @State private var expandNative = false

    private var selectedCert: LocalCert? {
        if let certId, let c = certs.items.first(where: { $0.id == certId }) { return c }
        if let sid = state.selectedCertId, let c = certs.items.first(where: { $0.id == sid }) { return c }
        return certs.items.first
    }

    private var profileLine: String {
        guard let c = selectedCert else { return "无描述文件" }
        if c.hasProfile {
            return c.bundleId.isEmpty ? "描述文件已就绪" : "描述文件：\(c.bundleId)"
        }
        return "描述文件缺失"
    }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard
                    appSettings
                    signSettings
                    certSection
                    injectSection
                    packSection

                    if let finished { doneCard(finished) }
                    if working {
                        HStack(spacing: 8) {
                            ProgressView().tint(Brand.cyan)
                            Text(opt.modifyOnly ? "正在解压、修改并重新打包，请保持前台…" : "正在解压、修改并重签名，请保持前台…")
                                .font(.system(size: 12.5)).foregroundColor(Brand.textSecond)
                        }
                        .brandCard(padding: 14)
                    }
                    if let errorText {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(errorText).font(.system(size: 12.5)).foregroundColor(Brand.red)
                                .lineSpacing(3)
                            Button {
                                InstallLogPresenter.present()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "doc.text.magnifyingglass")
                                    Text("查看运行日志")
                                }
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(Brand.cyan)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .brandCard(padding: 14)
                    }

                    if !state.isRegistered {
                        noticeCard(icon: "person.crop.circle.badge.exclamationmark",
                                   title: "签名前需要注册账号",
                                   text: "注册账号后才能获取 UDID 和使用签名。",
                                   action: "去注册") {
                            state.requestAuth(reason: "签名前必须先注册账号并获取 UDID")
                        }
                    } else if udidFetcher.udid.isEmpty && state.currentUdid.isEmpty {
                        noticeCard(icon: "iphone.slash",
                                   title: "还没有本机 UDID",
                                   text: "签名必须绑定设备，请先到「我的」获取本机 UDID。",
                                   action: "获取 UDID") {
                            state.openUdidInstallPage()
                        }
                    }

                    PrimaryButton(title: working ? (opt.modifyOnly ? "处理中…" : "签名中…")
                                  : (opt.modifyOnly ? "开始修改" : "开始签名"),
                                  systemImage: opt.modifyOnly ? "wand.and.stars" : "signature",
                                  enabled: canStart,
                                  loading: working) {
                        startSign()
                    }

                    if !LocalSigner.engineReady {
                        Text("这个包里没有编进签名引擎，需要重新构建带 zsign 的版本")
                            .font(.system(size: 11.5)).foregroundColor(Brand.orange)
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("签名设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
            .sheet(isPresented: $showImport) {
                ImportCertSheet().environmentObject(state)
            }
        }
    }

    // MARK: 顶部

    private var canStart: Bool {
        guard !working, finished == nil, LocalSigner.engineReady else { return false }
        guard state.isRegistered, !state.currentUdid.isEmpty else { return false }
        if opt.modifyOnly { return true }
        guard let c = selectedCert else { return false }
        return c.hasP12 && c.hasProfile
    }

    private func noticeCard(icon: String, title: String, text: String, action: String, tap: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.orange)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(2)
            }
            Spacer(minLength: 8)
            Button(action: tap) {
                Text(action)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Brand.orange)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Brand.orange.opacity(0.14)))
            }
            .buttonStyle(.plain)
        }
        .brandCard(padding: 14)
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            AppIconBadge(urlString: app.icon.isEmpty ? nil : app.icon, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.textPrimary)
                Text("v\(app.version) · \(sizeTextOf(app.size))").font(.system(size: 11.5)).foregroundColor(Brand.textSecond)
                HStack(spacing: 5) {
                    Circle().fill(LocalSigner.engineReady ? Brand.green : Brand.orange).frame(width: 6, height: 6)
                    Text(LocalSigner.engineReady ? "本地 zsign 引擎 · 全程离线" : "本地引擎未启用")
                        .font(.system(size: 10.5))
                        .foregroundColor(LocalSigner.engineReady ? Brand.green : Brand.orange)
                }
            }
            Spacer()
        }
        .brandCard()
    }

    // MARK: 应用设置

    private var appSettings: some View {
        SectionCard(title: "应用设置") {
            VStack(spacing: 0) {
                fieldRow(label: "名字") {
                    HStack(spacing: 6) {
                        TextField(app.name, text: $opt.displayName)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 13)).foregroundColor(Brand.textPrimary)
                            .submitLabel(.done)
                        if !opt.displayName.isEmpty && opt.displayName != app.name {
                            Button {
                                opt.displayName = app.name
                            } label: {
                                Text("还原")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(Brand.cyan)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                rowDivider

                Button {
                    pickIcon()
                } label: {
                    HStack(spacing: 10) {
                        Text("图标").font(.system(size: 13.5)).foregroundColor(Brand.textPrimary)
                        Spacer(minLength: 8)
                        if let img = iconPreview {
                            Image(uiImage: img).resizable().scaledToFill()
                                .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        Text(opt.iconPath.isEmpty ? "点击更换图标" : "已选择")
                            .font(.system(size: 12.5)).foregroundColor(Brand.textMuted)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Brand.textMuted)
                    }
                    .frame(height: rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                rowDivider

                fieldRow(label: "AppID") {
                    HStack(spacing: 6) {
                        TextField("com.yxqsign.app", text: $opt.bundleId)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(Brand.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.done)
                        if !opt.bundleId.isEmpty && opt.bundleId != app.bundleId {
                            Button {
                                opt.bundleId = app.bundleId
                            } label: {
                                Text("还原")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(Brand.cyan)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !opt.bundleId.isEmpty && !opt.bundleId.contains(".") {
                    Text("AppID 至少要带一个点，例如 com.yxqsign.app")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 8)
                }
                rowDivider

                fieldRow(label: "版本") {
                    TextField("不改则留空", text: $opt.version)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 12.5)).foregroundColor(Brand.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                rowDivider

                fieldRow(label: "最低支持的系统版本") {
                    TextField("不改则留空，如 12.0", text: $opt.minOS)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 12.5)).foregroundColor(Brand.textPrimary)
                        .keyboardType(.decimalPad)
                }
                rowDivider

                toggleRow("App多开", isOn: $opt.multiOpen)
            }
        }
    }

    // MARK: 签名设置

    private var signSettings: some View {
        SectionCard(title: "签名设置") {
            VStack(spacing: 0) {
                toggleRow("仅修改，不重新签名", isOn: $opt.modifyOnly)
                rowDivider
                toggleRow("开启文件访问", isOn: $opt.enableDocs)
                rowDivider
                toggleRow("删除跳转URL", isOn: $opt.removeURLTypes)
                rowDivider
                toggleRow("按证书适配（装不上时开）", isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: "yxq.adaptToProfile") },
                    set: { v in
                        UserDefaults.standard.set(v, forKey: "yxq.adaptToProfile")
                        opt.adaptToProfile = v
                    }))
                rowDivider
                toggleRow("保留原包名（优先于按证书适配）", isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: "yxq.forceKeepOriginalId") },
                    set: { v in
                        UserDefaults.standard.set(v, forKey: "yxq.forceKeepOriginalId")
                    }))
                rowDivider
                toggleRow("删除Plugins", isOn: $opt.removePlugins)
                rowDivider
                toggleRow("删除Watch", isOn: $opt.removeWatch)
                rowDivider
                toggleRow("移除设备限制", isOn: $opt.removeUISupported)
                rowDivider
                toggleRow("iPad 全屏", isOn: $opt.ipadFullScreen)
                rowDivider
                toggleRow("签名后移除 embedded.mobileprovision", isOn: $opt.removeProvision)
                rowDivider
                toggleRow("移除包内已有 Frameworks", isOn: $opt.removeFrameworks)
                rowDivider
                toggleRow("修复白图标", isOn: $opt.fixWhiteIcon)
                rowDivider
                toggleRow("清理越狱依赖文件", isOn: $opt.cleanJailbreak)
            }
        }
    }

    // MARK: 证书

    private var certSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("证书选择").font(.system(size: 12.5, weight: .medium)).foregroundColor(Brand.textMuted)
                Spacer()
                if opt.modifyOnly {
                    Text("只修改模式可不选证书").font(.system(size: 11)).foregroundColor(Brand.textMuted)
                }
            }
            .padding(.horizontal, 4)
            SectionCard {
                if certs.items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("还没有本地证书，先导入 .p12 与 .mobileprovision")
                            .font(.system(size: 12.5)).foregroundColor(Brand.orange)
                        GhostButton(title: "现在导入", systemImage: "square.and.arrow.down") {
                            showImport = true
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Menu {
                                ForEach(certs.items) { c in
                                    Button("\(c.name)（\(c.teamId.isEmpty ? "无 TeamID" : c.teamId)）") { certId = c.id; state.selectedCertId = c.id }
                                }
                                if let c = selectedCert {
                                    Divider()
                                    Button("重新选择描述文件") { pickProfile(for: c) }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.seal.fill").foregroundColor(Brand.cyan)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(selectedCert?.name ?? "签名证书")
                                            .font(.system(size: 13.5, weight: .medium)).foregroundColor(Brand.textPrimary)
                                            .lineLimit(1)
                                        Text(profileLine)
                                            .font(.system(size: 10.5))
                                            .foregroundColor(selectedCert?.hasProfile == true ? Brand.textMuted : Brand.orange)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.up.chevron.down").foregroundColor(Brand.textMuted)
                                }
                                .contentShape(Rectangle())
                            }
                            Button { showImport = true } label: {
                                Text("导入").font(.system(size: 11.5, weight: .medium)).foregroundColor(Brand.cyan)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(height: 58)

                        if let c = selectedCert, !c.hasProfile {
                            rowDivider
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12)).foregroundColor(Brand.orange)
                                Text("描述文件缺失，补选后才能签名")
                                    .font(.system(size: 12)).foregroundColor(Brand.orange)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 6)
                                Button { pickProfile(for: c) } label: {
                                    Text("补描述文件")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(Brand.blue.opacity(0.22)))
                                        .foregroundColor(Brand.cyan)
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(height: 48)
                        }
                    }
                }
            }
        }
    }

    // MARK: 注入设置

    private var injectSection: some View {
        SectionCard(title: "注入管理") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    infoChip(opt.weakInject ? "@weak" : "@load")
                    infoChip("\(opt.injectPath.rawValue)/xxx.dylib")
                    Spacer(minLength: 4)
                    Button {
                        showInjectSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Brand.cyan)
                    }
                    .buttonStyle(.plain)
                    Button {
                        loadNativePlugins(force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Brand.textMuted)
                    }
                    .buttonStyle(.plain)
                    .disabled(scanningNative)
                    Button {
                        pluginTab = 0
                        showPluginPicker = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Brand.green)
                    }
                    .buttonStyle(.plain)
                    Button {
                        addRuntime()
                    } label: {
                        Image(systemName: "bolt.horizontal.circle")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Brand.cyan)
                    }
                    .buttonStyle(.plain)
                }

                Picker("", selection: $pluginTab) {
                    Text("注入 \(opt.injectFiles.count + injectedDylibs.count)").tag(0)
                    Text("原生 \(nativePlugins.count)").tag(1)
                }
                .pickerStyle(.segmented)

                if pluginTab == 0 {
                    injectList
                } else {
                    nativeList
                }

                Text("标记移除会从宿主主程序 / 扩展卸载对应 LC，再删除包内文件。绿色胶囊是插件实际依赖的 framework。")
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
                    .lineSpacing(2)

                if !mainRPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("主程序 LC_RPATH:")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(Brand.textMuted)
                        ForEach(Array(mainRPaths.prefix(6).enumerated()), id: \.offset) { idx, rp in
                            Text("\(idx + 1). \(rp)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(Brand.textSecond)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .onAppear {
            // 进签名页先自动读一次包内插件；dylib 会进「注入」，framework 进「原生」
            loadNativePlugins(force: true)
            // AppID 默认填当前值，可随意改，改错了点「还原」
            if opt.bundleId.isEmpty { opt.bundleId = app.bundleId }
            // 名字同样默认填真实名称（正常字色、可直接改），不再留灰色占位符
            if opt.displayName.isEmpty { opt.displayName = app.name }
        }
        .onChange(of: pluginTab) { tab in
            if tab == 1 { loadNativePlugins() }
        }
        .sheet(isPresented: $showInjectSettings) {
            InjectSettingsSheet(opt: $opt)
        }
        .sheet(isPresented: $showPluginPicker) {
            PluginPickerSheet(onPick: { items in
                pluginTab = 0
                injectPlugins(items)
            }, onImportFile: {
                addPlugins()
            })
        }
    }

    @ViewBuilder
    private var injectList: some View {
        if opt.injectFiles.isEmpty && injectedDylibs.isEmpty {
            emptyPluginBox(text: "还没有注入插件，点右上角 + 从插件库选择")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                collapseRow(title: "注入插件", count: opt.injectFiles.count + injectedDylibs.count,
                            expanded: $expandInject)
                if expandInject {
                if !opt.injectFiles.isEmpty {
                    Text("手动注入")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(Brand.textMuted)
                    ForEach(opt.injectFiles, id: \.self) { path in
                        let name = (path as NSString).lastPathComponent
                        pluginCard(title: name,
                                   chips: injectChips(path),
                                   fallback: injectSubtitle(path),
                                   icon: name.lowercased().hasSuffix(".framework") ? "cube.box.fill" : "syringe.fill",
                                   tint: Brand.green) {
                            opt.injectFiles.removeAll { $0 == path }
                        }
                    }
                }
                if !injectedDylibs.isEmpty {
                    Text("包内已注入")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(Brand.textMuted)
                        .padding(.top, opt.injectFiles.isEmpty ? 0 : 2)
                    ForEach(injectedDylibs) { item in
                        pluginCard(title: item.name,
                                   chips: item.displayDependencies,
                                   fallback: "dylib · \(app.name)",
                                   icon: "syringe.fill",
                                   tint: Brand.green) {
                            removeInjectedDylib(item)
                        }
                    }
                }
                }
            }
        }
    }

    /// 插件列表默认折叠，点一下再展开（包内插件几十个时不用滚半天）
    private func collapseRow(title: String, count: Int, expanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { expanded.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(Brand.textSecond)
                Text("\(count) 项").font(.system(size: 11)).foregroundColor(Brand.textMuted)
                Spacer(minLength: 4)
                Text(expanded.wrappedValue ? "收起" : "展开")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(Brand.cyan)
                Image(systemName: expanded.wrappedValue ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold)).foregroundColor(Brand.cyan)
            }
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(Brand.cardLight)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var nativeList: some View {
        if scanningNative {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.8)
                Text("正在读取包内插件…")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textSecond)
                Spacer()
            }
            .padding(.vertical, 14)
        } else if nativePlugins.isEmpty {
            VStack(spacing: 9) {
                emptyPluginBox(text: nativeError ?? "还没有读取包内插件")
                Button {
                    loadNativePlugins(force: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                        Text("提取包内插件")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(Brand.green)
                }
                .buttonStyle(.plain)
            }
        } else {
            VStack(spacing: 8) {
                collapseRow(title: "包内插件", count: nativePlugins.count, expanded: $expandNative)
                if expandNative {
                    ForEach(nativePlugins) { item in
                        pluginCard(title: item.name,
                                   chips: item.displayDependencies,
                                   fallback: nativeSubtitle(item),
                                   icon: item.kind == "Framework" ? "cube.box.fill" :
                                         (item.kind == "扩展" ? "puzzlepiece.extension.fill" : "shippingbox.fill"),
                                   tint: Brand.green) {
                            removeNativePlugin(item)
                        }
                    }
                }
                Button {
                    loadNativePlugins(force: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                        Text("重新提取包内插件")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(Brand.green)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
    }

    private func infoChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundColor(Brand.textSecond)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Brand.cardLight))
            .overlay(Capsule().stroke(Brand.stroke.opacity(0.5), lineWidth: 1))
    }

    private func emptyPluginBox(text: String) -> some View {
        HStack {
            Image(systemName: "tray")
                .font(.system(size: 14))
                .foregroundColor(Brand.textMuted)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(Brand.textMuted)
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Brand.cardLight.opacity(0.65)))
    }

    private func pluginCard(title: String, chips: [String], fallback: String, icon: String, tint: Color,
                            onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(tint.opacity(0.13))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(tint)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                if chips.isEmpty {
                    Text(fallback)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(tint)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(tint.opacity(0.12)))
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(chips.prefix(3).enumerated()), id: \.offset) { _, chip in
                            Text(chip)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(tint)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(tint.opacity(0.12)))
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            Menu {
                Button("从列表移除", role: .destructive, action: onRemove)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Brand.textMuted)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(Brand.red.opacity(0.9))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.stroke.opacity(0.55), lineWidth: 1))
    }

    private func injectChips(_ path: String) -> [String] {
        MachOInspector.inspectPlugin(at: path).displayDependencies
    }

    private func injectSubtitle(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        if name.lowercased().hasSuffix(".framework") {
            return "Framework · \(opt.injectDir.rawValue)"
        }
        return "\(opt.weakInject ? "@weak" : "@load") · \(opt.injectPath.rawValue) · \(opt.injectDir.rawValue)"
    }

    private func nativeSubtitle(_ item: BundlePlugin) -> String {
        if item.kind == "扩展" {
            return "插件扩展 · \(app.name)"
        }
        if item.kind == "Framework" {
            return "主程序 (\(app.name))"
        }
        return "dylib · \(app.name)"
    }

    private func removeNativePlugin(_ item: BundlePlugin) {
        opt.removedNativePlugins.insert(item.relPath)
        if !item.installName.isEmpty, !opt.removedInstallNames.contains(item.installName) {
            opt.removedInstallNames.append(item.installName)
        }
        nativePlugins.removeAll { $0.id == item.id }
        state.showToast(.init(text: "已标记移除 \(item.name)，签名时生效", isError: false))
    }

    private func removeInjectedDylib(_ item: BundlePlugin) {
        opt.removedNativePlugins.insert(item.relPath)
        if !item.installName.isEmpty, !opt.removedInstallNames.contains(item.installName) {
            opt.removedInstallNames.append(item.installName)
        }
        injectedDylibs.removeAll { $0.id == item.id }
        state.showToast(.init(text: "已标记移除 \(item.name)，签名时生效", isError: false))
    }

    private func loadNativePlugins(force: Bool = false) {
        guard !scanningNative else { return }
        if !force && nativeLoadedFor == app.id { return }
        scanningNative = true
        nativeError = nil
        let ipa = pending.url(for: app)
        let exeName = app.exeName ?? ""
        Task {
            let scan = await Task.detached(priority: .userInitiated) {
                LocalSigner.scanBundleDetail(ipa, exeName: exeName)
            }.value
            let firstLoad = nativeLoadedFor == nil
            nativePlugins = scan.plugins.filter { !opt.removedNativePlugins.contains($0.relPath) }
            injectedDylibs = scan.injected.filter { !opt.removedNativePlugins.contains($0.relPath) }
            mainRPaths = scan.rpaths
            if scan.unzipCode != 0 {
                nativeError = "包解压失败（错误码 \(scan.unzipCode)）"
            } else if !scan.appFound {
                nativeError = "包内没找到 Payload/*.app"
            } else if scan.plugins.isEmpty && scan.injected.isEmpty {
                nativeError = "包内没有 Frameworks / PlugIns / dylib"
            }
            // 没有已注入 dylib 时，原生列表才有内容，自动切到原生；
            // 有 dylib 则留在「注入」，和原生 framework 分开显示。
            if firstLoad, opt.injectFiles.isEmpty, injectedDylibs.isEmpty, !nativePlugins.isEmpty {
                pluginTab = 1
            }
            nativeLoadedFor = app.id
            scanningNative = false
        }
    }

    // MARK: 打包

    private var packSection: some View {
        SectionCard(title: "IPA 打包") {
            HStack(spacing: 10) {
                Text("压缩级别").font(.system(size: 13.5)).foregroundColor(Brand.textPrimary)
                Spacer(minLength: 8)
                Picker("", selection: $opt.zipLevel) {
                    Text("速度").tag(1)
                    Text("大小").tag(9)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
            }
            .frame(height: rowHeight)
        }
    }

    private func doneCard(_ r: LocalSignResult) -> some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green)
                Text(opt.modifyOnly ? "修改完成 · \(r.name)" : "签名完成 · \(r.name)")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
                Spacer()
            }
            Text("已保存到「文件 → 已签名的 IPA」").font(.system(size: 11)).foregroundColor(Brand.textMuted)
            if opt.modifyOnly {
                Text("只修改模式不签名：产物需要用证书再签一次才能安装").font(.system(size: 11))
                    .foregroundColor(Brand.orange)
            } else {
                PrimaryButton(title: "安装到本机", systemImage: "arrow.down.app.fill") {
                    install(r)
                }
            }
        }
        .brandCard(padding: 14)
    }

    // MARK: 通用行（所有行统一高度，避免间距一大一小）

    private let rowHeight: CGFloat = 54

    private func fieldRow<C: View>(label: String, @ViewBuilder content: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13.5))
                .foregroundColor(Brand.textPrimary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 8)
            content().frame(maxWidth: 220)
        }
        .frame(height: rowHeight)
        .contentShape(Rectangle())
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13.5))
                .foregroundColor(Brand.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn).labelsHidden().tint(Brand.cyan)
        }
        .frame(height: rowHeight)
        .contentShape(Rectangle())
    }

    private var rowDivider: some View {
        Divider().overlay(Brand.stroke)
    }

    private var iconPreview: UIImage? {
        guard !opt.iconPath.isEmpty else { return nil }
        return UIImage(contentsOfFile: opt.iconPath)
    }

    // MARK: 动作

    private func pickIcon() {
        let sheet = UIAlertController(title: "更换图标", message: "图标会压成 1024×1024 的 PNG 打进包里", preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: "文件", style: .default) { _ in
            FilePickerCoordinator.present([.png, .jpeg]) { url in
                guard let url else { return }
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("icon-\(UUID().uuidString).png")
                try? FileManager.default.removeItem(at: dst)
                if url.pathExtension.lowercased() == "png" {
                    try? FileManager.default.copyItem(at: url, to: dst)
                    opt.iconPath = dst.path
                } else if let img = UIImage(contentsOfFile: url.path), let saved = self.saveIconImage(img) {
                    opt.iconPath = saved.path
                }
            }
        })

        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            sheet.addAction(UIAlertAction(title: "相机", style: .default) { _ in
                ImagePickerCoordinator.present(source: .camera) { img in
                    if let img, let saved = self.saveIconImage(img) { self.opt.iconPath = saved.path }
                }
            })
        }

        if UIImagePickerController.isSourceTypeAvailable(.photoLibrary) {
            sheet.addAction(UIAlertAction(title: "相册", style: .default) { _ in
                ImagePickerCoordinator.present(source: .photoLibrary) { img in
                    if let img, let saved = self.saveIconImage(img) { self.opt.iconPath = saved.path }
                }
            })
        }

        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = UIApplication.shared.windows.first
            pop.sourceRect = CGRect(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        topPresenter()?.present(sheet, animated: true)
    }

    /// 相册 / 相机图统一裁成方图并压到 1024，避免非 PNG 或超大图打不进包
    private func saveIconImage(_ image: UIImage) -> URL? {
        let side: CGFloat = 1024
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let out = renderer.image { _ in
            let w = max(image.size.width, 1)
            let h = max(image.size.height, 1)
            let scale = max(side / w, side / h)
            let dw = w * scale
            let dh = h * scale
            image.draw(in: CGRect(x: (side - dw) / 2, y: (side - dh) / 2, width: dw, height: dh))
        }
        guard let data = out.pngData() else { return nil }
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("icon-\(UUID().uuidString).png")
        do {
            try data.write(to: dst)
            return dst
        } catch {
            return nil
        }
    }

    private func topPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let p = top?.presentedViewController { top = p }
        if let nav = top as? UINavigationController { return nav.visibleViewController ?? nav }
        return top
    }

    /// 加入内置注入运行库（ElleKit），加了它 deb 里的 hook 插件才能真正生效
    private func addRuntime() {
        state.showToast(.init(text: "正在下载注入运行库…", isError: false))
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let lib = try PluginRemote.runtime("ellekit")
                let inj = try PluginRemote.runtime("injector")
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("libellekit.dylib")
                let dst2 = FileManager.default.temporaryDirectory.appendingPathComponent("libinjector.dylib")
                try? FileManager.default.removeItem(at: dst)
                try? FileManager.default.removeItem(at: dst2)
                try FileManager.default.copyItem(at: lib, to: dst)
                try FileManager.default.copyItem(at: inj, to: dst2)
                DispatchQueue.main.async {
                    var added = 0
                    for f in [dst, dst2] where !self.opt.injectFiles.contains(f.path) {
                        self.opt.injectFiles.insert(f.path, at: 0)
                        added += 1
                    }
                    state.showToast(.init(text: added > 0 ? "已加入 ElleKit 运行库（排在最前，先加载）" : "运行库已经在列表里了", isError: false))
                }
            } catch {
                DispatchQueue.main.async {
                    state.showToast(.init(text: error.localizedDescription, isError: true))
                }
            }
        }
    }

    /// 从手机文件里选插件（备用入口）：dylib / framework 直接加，deb / zip 先解包再挑 dylib
    private func addPlugins() {
        FilePickerCoordinator.present([.item]) { url in
            guard let url else { return }
            stagePlugin(url)
        }
    }

    /// 插件库里勾选的插件，直接进注入列表，不弹系统文件选择器
    /// 老版本存盘用的是 UUID 文件名，这里按显示名复制一份再注入，保证 dylib 名字和插件名一致
    private func injectPlugins(_ items: [PluginFile]) {
        for p in items {
            let src = PluginStore.shared.dir.appendingPathComponent(p.fileName)
            var name = p.name.isEmpty ? p.fileName : p.name
            if (name as NSString).pathExtension.isEmpty {
                let e = (p.fileName as NSString).pathExtension
                if !e.isEmpty { name += ".\(e)" }
            }
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dst)
            if (try? FileManager.default.copyItem(at: src, to: dst)) != nil {
                stagePlugin(dst)
            } else {
                stagePlugin(src)
            }
        }
    }

    /// 单个插件落地：dylib / framework 直接用，deb / zip 解开后挑 dylib
    private func stagePlugin(_ url: URL) {
            let ext = url.pathExtension.lowercased()
            guard ext == "dylib" || ext == "framework" || ext == "deb" || ext == "zip" else {
                state.showToast(.init(text: "支持 dylib / framework / deb / zip", isError: true))
                return
            }
            if ext == "deb" || ext == "zip" {
                // 解包后再注入：deb 走 ar+gz+tar，zip 走本机 unzip
                let staged = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: staged)
                try? FileManager.default.copyItem(at: url, to: staged)
                if ext == "deb" {
                    state.showToast(.init(text: "正在解包 deb…", isError: false))
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let found = try PluginUnpack.unpack(staged, into: FileManager.default.temporaryDirectory)
                        DispatchQueue.main.async {
                            var added = 0
                            for f in found where !self.opt.injectFiles.contains(f.path) {
                                self.opt.injectFiles.append(f.path)
                                added += 1
                            }
                            let names = found.prefix(3).map { $0.lastPathComponent }.joined(separator: "、")
                            state.showToast(.init(text: added > 0 ? "已加入 \(added) 个：\(names)" : "这些插件已经在列表里了", isError: added == 0))
                        }
                    } catch {
                        DispatchQueue.main.async {
                            state.showToast(.init(text: error.localizedDescription, isError: true))
                        }
                    }
                }
                return
            }
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.copyItem(at: url, to: dst)
            if !opt.injectFiles.contains(dst.path) { opt.injectFiles.append(dst.path) }
    }

    private func install(_ r: LocalSignResult) {
        // 全本机安装：App 内起临时 HTTP 服务，系统安装器直接取包（局域网优先，回环兜底），不经过任何服务器
        DeviceInstaller.shared.install(ipa: r.ipa, bundleId: r.bundleId,
                                       version: r.version, title: r.name) { outcome in
            switch outcome {
            case .started:
                state.showToast(.init(text: "已交给系统安装，回桌面看进度即可", isError: false))
            case .ota(let links):
                InstallHelper.install(links, fallback: nil)
            case .needCA:
            DeviceInstaller.presentTrustGuide()
            case .failed(let reason):
                state.showToast(.init(text: "安装没起来（\(reason)），可到「文件 → 已签名的 IPA」分享安装", isError: true))
            }
        }
    }

    private func pickProfile(for cert: LocalCert) {
        FilePickerCoordinator.present([.item]) { url in
            guard let url else { return }
            do {
                let staged = try FileInbox.stage(url)
                let updated = try LocalCertStore.shared.attachProfile(staged, to: cert)
                state.showToast(.init(text: "描述文件已补上：\(updated.bundleId)", isError: false))
            } catch {
                state.showToast(.init(text: error.localizedDescription, isError: true))
            }
        }
    }

    private func startSign() {
        guard state.isRegistered else {
            state.requestAuth(reason: "签名前必须先注册账号并获取 UDID")
            return
        }
        guard !state.currentUdid.isEmpty else {
            state.showToast(.init(text: "请先获取本机 UDID 后再签名", isError: true))
            state.openUdidInstallPage()
            return
        }
        working = true
        errorText = nil
        finished = nil
        Task {
            do {
                let r = try await LocalSigner.shared.sign(ipa: pending.url(for: app),
                                                          cert: selectedCert,
                                                          options: opt)
                finished = r
                // 不删除原包：签完仍留在「未签名」列表，可再次签名或对比
                NotificationCenter.default.post(name: .yxqSignedChanged, object: nil)
                state.showToast(.init(text: opt.modifyOnly ? "修改完成，已保存" : "签名成功，已保存", isError: false))
            } catch {
                errorText = error.localizedDescription
                InstallLog.shared.add("签名失败：\(error.localizedDescription)")
                // 失败时直接把诊断日志弹出来，不用用户去找入口
                InstallLogPresenter.showNow()
            }
            working = false
        }
    }
}

// MARK: - 未签名应用信息

@MainActor
struct PendingAppInfoSheet: View {
    let app: PendingApp
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var state: AppState
    @ObservedObject private var pending = PendingAppStore.shared

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        PendingIconBadge(app: app, size: 74)
                        Text(app.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        Text("v\(app.version)")
                            .font(.system(size: 12))
                            .foregroundColor(Brand.textSecond)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .brandCard()

                    VStack(spacing: 0) {
                        row("名称", app.name)
                        Divider().overlay(Brand.stroke)
                        row("版本", app.version)
                        Divider().overlay(Brand.stroke)
                        row("Bundle ID", app.bundleId.isEmpty ? "未读到" : app.bundleId, mono: true)
                        Divider().overlay(Brand.stroke)
                        row("可执行文件", app.exeName ?? "—", mono: true)
                        Divider().overlay(Brand.stroke)
                        row("最低系统", app.minOS ?? "—")
                        Divider().overlay(Brand.stroke)
                        row("大小", ByteCountFormatter.string(fromByteCount: Int64(app.size), countStyle: .file))
                        Divider().overlay(Brand.stroke)
                        row("来源", (app.origin ?? "local") == "download" ? "软件源下载" : "本机导入")
                        Divider().overlay(Brand.stroke)
                        row("添加日期", app.addedAt)
                    }
                    .brandCard(padding: 0)

                    Text("这些信息是导入时自动从 IPA 的 Info.plist 读出来的，图标也从包里抽取，不需要联网。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)

                    GhostButton(title: "删除这个包", systemImage: "trash") {
                        pending.remove(app)
                        dismiss()
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("应用信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    private func row(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, weight: mono ? .regular : .medium, design: mono ? .monospaced : .default))
                .foregroundColor(Brand.textPrimary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - 已签名包信息

@MainActor
struct SignedItemInfoSheet: View {
    let item: SignedItem
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var state: AppState

    private var sizeText: String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: item.url.path)
        let bytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        signedIcon
                        Text(item.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                        Text("v\(item.version)" + (item.modifyOnly ? " · 仅修改" : " · 已签名"))
                            .font(.system(size: 12))
                            .foregroundColor(Brand.textSecond)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .brandCard()

                    VStack(spacing: 0) {
                        row("名称", item.name)
                        Divider().overlay(Brand.stroke)
                        row("版本", item.version)
                        Divider().overlay(Brand.stroke)
                        row("Bundle ID", item.bundleId.isEmpty ? "未读到" : item.bundleId, mono: true)
                        Divider().overlay(Brand.stroke)
                        row("大小", sizeText)
                        Divider().overlay(Brand.stroke)
                        row("文件名", item.url.lastPathComponent, mono: true)
                        Divider().overlay(Brand.stroke)
                        row("位置", item.url.deletingLastPathComponent().path, mono: true)
                    }
                    .brandCard(padding: 0)

                    HStack(spacing: 10) {
                        GhostButton(title: "分享 / 导出", systemImage: "square.and.arrow.up") {
                            share()
                        }
                        GhostButton(title: "删除", systemImage: "trash") {
                            try? FileManager.default.removeItem(at: item.url)
                            NotificationCenter.default.post(name: .yxqSignedChanged, object: nil)
                            dismiss()
                        }
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("已签名应用")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    @ViewBuilder
    private var signedIcon: some View {
        if let path = item.iconPath, let img = UIImage(contentsOfFile: path) {
            Image(uiImage: img)
                .resizable().scaledToFill()
                .frame(width: 74, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Brand.cardLight)
                .frame(width: 74, height: 74)
                .overlay(Image(systemName: "app.badge.checkmark")
                    .font(.system(size: 28)).foregroundColor(Brand.cyan))
        }
    }

    private func row(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundColor(Brand.textSecond)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, weight: mono ? .regular : .medium, design: mono ? .monospaced : .default))
                .foregroundColor(Brand.textPrimary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func share() {
        let vc = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let win = scene.windows.first(where: { $0.isKeyWindow }),
              let root = win.rootViewController else { return }
        root.present(vc, animated: true)
    }
}

// MARK: - 动态库注入设置（参考图同款）

struct InjectSettingsSheet: View {
    @Binding var opt: SignOptions
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("动态库注入设置")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)

                    settingBlock(title: "注入方式") {
                        Picker("", selection: $opt.weakInject) {
                            Text("@load").tag(false)
                            Text("@weak").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }

                    settingBlock(title: "注入路径") {
                        Picker("", selection: $opt.injectPath) {
                            ForEach(InjectPathMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    settingBlock(title: "注入位置") {
                        Picker("", selection: $opt.injectDir) {
                            ForEach(InjectDir.allCases) { dir in
                                Text(dir.rawValue).tag(dir)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Text("当前写法：\(opt.weakInject ? "@weak" : "@load") · \(opt.injectPath.rawValue)/xxx.dylib · \(opt.injectDir.rawValue)\n" +
                         "@executable / @loader 会自动带上 Frameworks/；@rpath 只写 @rpath/文件名，需要主程序已有对应 LC_RPATH。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)

                    PrimaryButton(title: "完成", systemImage: "checkmark", enabled: true, loading: false) {
                        dismiss()
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("注入设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    @ViewBuilder
    private func settingBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Brand.textSecond)
            content()
        }
        .padding(14)
        .brandCard(padding: 0)
    }
}



// MARK: - 插件选择弹窗（点 + 号直接从这里挑，不调系统文件选择器）

private struct PluginPickerSheet: View {
    @ObservedObject private var store = PluginStore.shared
    let onPick: ([PluginFile]) -> Void
    let onImportFile: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("从插件库里选，勾中的插件会跟着签名一起注入。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textSecond)

                    if store.items.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.system(size: 26)).foregroundColor(Brand.textMuted)
                            Text("插件库还是空的")
                                .font(.system(size: 13, weight: .medium)).foregroundColor(Brand.textPrimary)
                            Text("先去「工具 → 插件库」下载，或点下面的「从手机文件导入」。")
                                .font(.system(size: 11.5)).foregroundColor(Brand.textMuted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                    } else {
                        ForEach(store.items) { p in
                            pluginRow(p)
                        }
                    }

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onImportFile() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus").font(.system(size: 14, weight: .medium))
                            Text("从手机文件导入…").font(.system(size: 13))
                            Spacer()
                        }
                        .foregroundColor(Brand.textSecond)
                        .padding(.vertical, 12).padding(.horizontal, 12)
                        .background(Brand.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle("选择插件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "加入" : "加入 \(selected.count)") {
                        let picked = store.items.filter { selected.contains($0.id) }
                        dismiss()
                        onPick(picked)
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }

    private func pluginRow(_ p: PluginFile) -> some View {
        let low = p.fileName.lowercased()
        let isArchive = low.hasSuffix("zip") || low.hasSuffix("deb")
        let on = selected.contains(p.id)
        return Button {
            if on { selected.remove(p.id) } else { selected.insert(p.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isArchive ? "shippingbox.fill" : "syringe.fill")
                    .font(.system(size: 14))
                    .foregroundColor(Brand.green)
                    .frame(width: 26, height: 26)
                    .background(Brand.cardLight)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                        .lineLimit(1)
                    Text("\(sizeText(p.size)) · \(p.addedAt)")
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(on ? Brand.green : Brand.textMuted)
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .background(Brand.card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func sizeText(_ bytes: Int) -> String {
        let b = Double(bytes)
        if b >= 1024 * 1024 { return String(format: "%.1f MB", b / 1024 / 1024) }
        return String(format: "%.0f KB", max(1, b / 1024))
    }
}