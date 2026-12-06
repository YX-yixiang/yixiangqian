//
//  SourceView.swift
//  艺祥签
//

import SwiftUI
import UIKit

private extension String {
    var urlEncoded: String {
        addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? self
    }
}

/// 把不同软件源的分类写法统一到固定分类
private func repoCategoryName(_ raw: String?) -> String {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "未分类" }
    let s = raw.lowercased()
    if s.contains("插件") || s.contains("plugin") || s.contains("tweak") || s.contains("dylib") { return "插件" }
    if s.contains("游戏") || s.contains("game") || s.contains("gaming") { return "游戏" }
    if s.contains("社交") || s.contains("social") || s.contains("chat") { return "社交" }
    if s.contains("影音") || s.contains("视频") || s.contains("音乐") || s.contains("video") || s.contains("movie") || s.contains("music") || s.contains("media") { return "影音" }
    if s.contains("工具") || s.contains("tool") || s.contains("utility") || s.contains("utilities") { return "工具" }
    if raw == "应用" || raw == "其他" { return raw }
    return "未分类"
}

// MARK: - 软件源（首页）

@MainActor
struct SourceView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var store = RepoSourceStore.shared
    @ObservedObject private var palette = Palette.shared
    @ObservedObject private var downloader = DownloadCenter.shared
    @ObservedObject private var pendingStore = PendingAppStore.shared

    @State private var repoURL = RepoSourceStore.fallback.url
    @State private var repo: RepoDocument?
    @State private var apps: [RepoApp] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var selectedCategory = "全部"
    @State private var lastRefresh: Date?
    @State private var showSources = false
    @State private var detailApp: RepoApp?
    @State private var showSearch = false
    @State private var keyword = ""
    @State private var showDownloads = false
    /// 是否正在刷新（下拉刷新和右上角刷新按钮共用）
    @State private var refreshing = false

    var body: some View {
        AppNavigation {
            VStack(spacing: 0) {
                topBar
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        RefreshBridge(tintColor: UIColor(Brand.textMuted), isRefreshing: refreshing) {
                            triggerRefresh()
                        }
                        .frame(height: 0)
                        if showSearch {
                            searchBar
                        }
                        noticeCard
                        sourceHint
                        categoryBar
                        content
                        if let errorText {
                            Text(errorText)
                                .font(.system(size: 11.5))
                                .foregroundColor(Brand.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showSources) {
                SourceListView(store: store) { picked in
                    repoURL = picked.url
                    Task { await loadRepo() }
                }
                .environmentObject(state)
            }
            .sheet(isPresented: $showDownloads) {
                DownloadTasksSheet()
                    .environmentObject(state)
            }
            .sheet(item: $detailApp) { app in
                RepoAppDetailSheet(app: app,
                                   repoName: sourceName,
                                   repoURL: repoURL,
                                   repoLocked: repo?.deviceLocked ?? false,
                                   unlockURL: repo?.unlockUrl ?? "",
                                   unlocked: repo?.unlocked,
                                   onUnlocked: { Task { await loadRepo() } })
                    .environmentObject(state)
            }
            .task {
                await state.refreshSources()
                await state.refreshMe()
                await store.refreshDefault()
                let active = store.active
                if active.url != repoURL { repoURL = active.url }
                if apps.isEmpty { await reload(force: false) }
            }
            // UDID 可能在进入本页之后才获取到：一旦拿到就重新拉源，让源站立刻按新 UDID 判断解锁
            .onChange(of: state.currentUdid) { udid in
                guard !udid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                Task { await loadRepo() }
            }
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { showSources = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "tray.full.fill").font(.system(size: 12, weight: .semibold))
                    Text("软件源").font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    Capsule().fill(Brand.cardLight)
                        .overlay(Capsule().stroke(Brand.stroke, lineWidth: 1))
                )
                .foregroundColor(Brand.cyan)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Text("软件列表")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Brand.textPrimary)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                circleButton("arrow.clockwise") { triggerRefresh() }
                circleButton("magnifyingglass") { withAnimation { showSearch.toggle() } }
                circleButton("arrow.down.to.line.compact") { showDownloads = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func circleButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.accent)
                .frame(width: 38, height: 38)
                .background(
                    Circle().fill(Brand.card)
                        .overlay(Circle().stroke(Brand.stroke, lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(Brand.textMuted).font(.system(size: 13))
            TextField("搜应用名 / bundle id", text: $keyword)
                .font(.system(size: 13))
                .foregroundColor(Brand.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !keyword.isEmpty {
                Button { keyword = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(Brand.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Brand.card)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        )
    }

    // MARK: 源信息卡

    private var sourceCard: some View {
        VStack(spacing: 6) {
            Text(repo?.name ?? "艺祥定制")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.textPrimary)
            infoLine("刷新时间", refreshText)
            infoLine("到期时间", expireText)
            infoLine("软件个数", "\(apps.count)")
            infoLine("近期数量", "\(recentCount)")
            infoLine("拉黑数量", "\(blackCount)")
            infoLine("设备", deviceText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Brand.card)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        )
        .overlay(alignment: .topTrailing) {
            Button { showSources = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text("切换软件源")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundColor(Brand.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    Capsule().fill(Brand.accent.opacity(0.1))
                        .overlay(Capsule().stroke(Brand.accent.opacity(0.28), lineWidth: 1))
                )
                .padding(10)
            }
            .buttonStyle(.plain)
        }
    }

    /// 源站公告（message）：轻松签系的源把解锁期限、授权 UDID、总资源数都写在这里
    @ViewBuilder
    private var noticeCard: some View {
        let text = noticeText
        if !text.isEmpty {
            VStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Brand.accent)
                    Text(noticeTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Brand.card)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )
        }
    }

    private var noticeTitle: String {
        if let n = repo?.name, !n.isEmpty {
            return "\(n) · 源站公告"
        }
        return "源站公告"
    }

    private var noticeText: String {
        guard let raw = repo?.message, !raw.isEmpty else { return "" }
        let lines = raw.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty && !line.allSatisfy { $0 == "~" || $0 == "～" || $0 == "-" }
            }
        return lines.joined(separator: "\n")
    }

    /// 从源站公告里取「解锁码到期时间」
    private var unlockedExpire: String {
        guard let raw = repo?.message else { return "" }
        guard let r = raw.range(of: "解锁码到期时间") else { return "" }
        let tail = raw[r.upperBound...]
        guard let m = tail.range(of: #"\d{4}-\d{1,2}-\d{1,2}( \d{1,2}:\d{2}(:\d{2})?)?"#, options: .regularExpression) else { return "" }
        return String(tail[m])
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text("\(label)：").font(.system(size: 12.5)).foregroundColor(Brand.textSecond)
            Text(value).font(.system(size: 12.5)).foregroundColor(Brand.textPrimary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// 源未解锁时给出提示（嗨签类源：未解锁只能查看，不能下载）
    @ViewBuilder
    private var sourceHint: some View {
        if state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "iphone.slash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Brand.orange)
                Text("还没有本机 UDID，源站无法判断是否已解锁。先到「我的」获取 UDID，回来会自动重新判断")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textSecond)
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Brand.orange.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Brand.orange.opacity(0.35), lineWidth: 1)
                    )
            )
        } else if let doc = repo, doc.deviceLocked {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Brand.orange)
                Text("源站返回本机 UDID 未解锁，只能查看；到源站登记该 UDID 后下拉刷新")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textSecond)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Brand.orange.opacity(0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Brand.orange.opacity(0.35), lineWidth: 1)
                    )
            )
        }
    }

    // MARK: 分类

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { c in
                    let active = c == selectedCategory
                    Button { withAnimation(.easeOut(duration: 0.18)) { selectedCategory = c } } label: {
                        Text(c)
                            .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(active ? Brand.accent : Brand.card)
                                    .overlay(Capsule().stroke(active ? Brand.accent : Brand.stroke, lineWidth: 1))
                            )
                            .foregroundColor(active ? Color.white : Brand.textSecond)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: 列表

    @ViewBuilder
    private var content: some View {
        if loading && apps.isEmpty {
            VStack(spacing: 10) {
                ProgressView().tint(Brand.cyan)
                Text("正在读取软件源…").font(.system(size: 12)).foregroundColor(Brand.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else if filtered.isEmpty {
            EmptyStateView(icon: "tray", title: apps.isEmpty ? "这个源里还没有应用" : "没有匹配的应用",
                           subtitle: apps.isEmpty ? "在后台应用库里上架应用后，这里会自动出现" : "换个分类或关键词试试")
        } else {
            VStack(spacing: 12) {
                ForEach(filtered) { app in
                    appRow(app)
                }
            }
        }
    }

    private func appRow(_ app: RepoApp) -> some View {
        let category = displayCategory(app.category)
        let appNeedsUnlock = app.locked && app.url == nil
        let sourceLocked = repo?.deviceLocked ?? false
        let unlockColor: Color = (appNeedsUnlock || sourceLocked) ? Brand.orange : Brand.accent
        let unlockText: String = {
            if appNeedsUnlock { return "需解锁" }
            if sourceLocked { return "源站未解锁" }
            // 公开源且本机未登记时，免费应用仍然可以直接下载，不能整源标成未解锁
            if let u = repo?.unlocked, u == false { return "可直接下载" }
            if let u = repo?.unlocked, u == true { return "已解锁" }
            return app.udidStateText
        }()
        let activeJob = app.url.flatMap { u in
            downloader.jobs.first { $0.url == u && ($0.status == "下载中" || $0.status == "已暂停") }
        }
        let imported = pendingStore.items.contains {
            (!($0.bundleId.isEmpty) && $0.bundleId == (app.bundleId ?? "")) || $0.name == app.name
        }
        let buttonText = activeJob.map { "下载 \(Int(max(0, min(1, $0.progress)) * 100))%" }
            ?? (imported ? "已导入" : "查看")
        let buttonColor = activeJob != nil ? Brand.orange : (imported ? Brand.green : Brand.accent)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                AppIconBadge(urlString: app.icon, size: 56, baseURL: RepoSourceStore.shared.activeURL)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                            .lineLimit(1)
                        TagView(text: category, color: Brand.accent)
                    }
                    HStack(spacing: 8) {
                        Text("v\(app.version ?? "1.0")")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Brand.red)
                        Text(app.size == nil ? "大小未知" : "[\(sizeText(app.size))]")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(Brand.orange)
                    }
                    HStack(spacing: 8) {
                        TagView(text: unlockText, color: unlockColor)
                        Text("更新于 \(dateText(app.updated))")
                            .font(.system(size: 10.5))
                            .foregroundColor(Brand.textMuted)
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "tray.full.fill")
                            .font(.system(size: 9))
                        Text("来源 · \(sourceName)")
                            .font(.system(size: 10.5))
                            .lineLimit(1)
                    }
                    .foregroundColor(Brand.textMuted)
                }
                Spacer(minLength: 0)
                Button { detailApp = app } label: {
                    Text(buttonText)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(buttonColor.opacity(0.1))
                                .overlay(Capsule().stroke(buttonColor.opacity(0.5), lineWidth: 1))
                        )
                        .foregroundColor(buttonColor)
                }
                .buttonStyle(.plain)
            }
            if let d = app.description, !d.isEmpty {
                Text(d)
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textSecond)
                    .lineSpacing(2)
                    .lineLimit(2)
            }
        }
        .brandCard(radius: 18, padding: 14)
    }

    // MARK: 数据

    private var filtered: [RepoApp] {
        let cat = selectedCategory
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        return apps.filter { a in
            let c = displayCategory(a.category)
            let catOK = (cat == "全部") || (cat == c)
            let kwOK = kw.isEmpty
                || a.name.localizedCaseInsensitiveContains(kw)
                || (a.bundleId ?? "").localizedCaseInsensitiveContains(kw)
            return catOK && kwOK
        }
    }

    /// 只显示源里真实存在的分类，避免一排空分类让人以为没识别
    private var categories: [String] {
        var list = ["全部"]
        for a in apps {
            let c = displayCategory(a.category)
            if !list.contains(c) { list.append(c) }
        }
        return list
    }

    private func displayCategory(_ raw: String?) -> String {
        repoCategoryName(raw)
    }

    private var sourceName: String {
        let n = (repo?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? (store.active.name.isEmpty ? "未知软件源" : store.active.name) : n
    }

    private var recentCount: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return apps.filter { if let u = parseDate($0.updated) { return u >= cutoff } else { return false } }.count
    }

    private var blackCount: Int {
        // 源里被拉黑下架的应用（服务端 status=0）不会出现在列表中，这里统计源字段
        repo?.blackCount ?? 0
    }

    private var deviceText: String {
        if let udid = state.user?.udid, !udid.isEmpty { return udid }
        return "未绑定设备"
    }

    private var refreshText: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: lastRefresh ?? Date())
    }

    private var expireText: String {
        // 软件源的「到期时间」只表示本机 UDID 在源站的解锁有效期，不能拿账号试用期冒充
        // 轻松签系源把解锁期限写在公告的「解锁码到期时间」里，优先用它
        let unlocked = unlockedExpire
        if !unlocked.isEmpty { return unlocked }
        if let e = repo?.expireAt, !e.isEmpty { return e }
        if let m = repo?.message, m.contains("未解锁") { return "未解锁" }
        return "未登记"
    }

    private func sizeText(_ bytes: Int?) -> String {
        guard let bytes, bytes > 0 else { return "未知" }
        let mb = Double(bytes) / 1024.0 / 1024.0
        return String(format: "%.2fM", mb)
    }

    private func parseDate(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        for f in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = f
            if let d = df.date(from: s) { return d }
        }
        return nil
    }

    private func dateText(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "—" }
        if let d = parseDate(s) {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm"
            return df.string(from: d)
        }
        return String(s.prefix(16)).replacingOccurrences(of: "T", with: " ")
    }

    /// 下拉刷新和右上角刷新按钮共用：防重入，刷新完再收掉系统转圈
    @MainActor
    private func triggerRefresh() {
        guard !refreshing else { return }
        refreshing = true
        Task { @MainActor in
            await reload(force: true)
            try? await Task.sleep(nanoseconds: 250_000_000)
            refreshing = false
        }
    }

    @MainActor
    private func reload(force: Bool) async {
        if !force && !apps.isEmpty { return }
        await loadRepo()
        await state.refreshSources()
    }

    @MainActor
    func loadRepo() async {
        var raw = repoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.lowercased().hasPrefix("http") { raw = "https://" + raw }
        guard let url = URL(string: raw) else {
            errorText = "地址格式不正确"
            return
        }
        // 软件源靠 UDID 判断本机是否已解锁：带上本机 UDID 再拉源。
        // 注意参数名必须同时有小写 udid（多数源读 $_GET['udid']，只传大写会被当成没登录）
        var finalURL = url
        let udid = state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
        if !udid.isEmpty, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            var q = comps.queryItems ?? []
            q.removeAll { ["UDID", "udid"].contains($0.name) }
            q.append(URLQueryItem(name: "udid", value: udid))
            q.append(URLQueryItem(name: "UDID", value: udid))
            comps.queryItems = q
            if let u = comps.url { finalURL = u }
        }
        loading = true
        errorText = nil
        do {
            var req = URLRequest(url: finalURL)
            req.timeoutInterval = 15
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: req)
            try Task.checkCancellation()
            let doc = try JSONDecoder().decode(RepoDocument.self, from: data)
            repo = doc
            apps = doc.apps ?? []
            lastRefresh = Date()
            if apps.isEmpty { errorText = "源里没有解析到应用" }
        } catch is CancellationError {
            // 被新的刷新或页面切换取消，属于正常现象，不报错
        } catch let err as URLError where err.code == .cancelled {
            // 同上（URLSession 取消会抛 -999）
        } catch {
            errorText = "解析失败：\(error.localizedDescription)"
        }
        loading = false
    }
}

// MARK: - 软件源管理（首页左上角进入）

@MainActor
struct SourceListView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var store: RepoSourceStore
    var onPick: (RepoSource) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    onPick(store.active)
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Brand.cardLight).overlay(Circle().stroke(Brand.stroke, lineWidth: 1)))
                }
                .buttonStyle(.plain)

                Spacer()

                Button { showAdd = true } label: {
                    Text("添加")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.accent.opacity(0.55), lineWidth: 1)))
                        .foregroundColor(Brand.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 12)

            List {
                ForEach(store.items) { s in
                    row(s)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 18, bottom: 6, trailing: 18))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !s.isBuiltin {
                                Button(role: .destructive) {
                                    store.remove(s.url)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                }
                if store.items.count <= 1 {
                    Text("内置源固定不可删除；自己添加的源可以在行上左滑删除。")
                        .font(.system(size: 11.5))
                        .foregroundColor(Brand.textMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .yxqHideScrollBackground()
            .background(Color.clear)
        }
        .background(Brand.bgGradient.ignoresSafeArea())
        .sheet(isPresented: $showAdd) {
            AddRepoSourceSheet(store: store)
                .environmentObject(state)
                .yxqDetents(height: 430)
        }
    }

    private func row(_ s: RepoSource) -> some View {
        let active = s.url == store.activeURL
        return Button {
            store.setActive(s.url)
            onPick(s)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                AppIconBadge(urlString: s.icon.isEmpty ? nil : s.icon, size: 62, baseURL: s.url)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(s.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Brand.accent)
                            .lineLimit(1)
                        if s.isBuiltin {
                            Text("内置").font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Brand.accent.opacity(0.16)))
                                .foregroundColor(Brand.accent)
                        }
                    }
                    Text(s.bundleId)
                        .font(.system(size: 12.5))
                        .foregroundColor(Brand.textSecond)
                        .lineLimit(1)
                    Text(s.isBuiltin ? "官方内置源 · 免配置" : s.url)
                        .font(.system(size: 11.5, design: s.isBuiltin ? .default : .monospaced))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Brand.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(active ? Brand.accent : Brand.stroke, lineWidth: active ? 1.6 : 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !s.isBuiltin {
                Button("删除这个源", role: .destructive) { store.remove(s.url) }
            }
        }
    }
}

// MARK: - 添加软件源

@MainActor
struct AddRepoSourceSheet: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var store: RepoSourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var url = ""
    @State private var name = ""
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("填入源地址（服务端返回的 repo JSON 或直链），解析后会自动读取源名称与图标。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)

                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                        TextField("", text: $url)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundColor(Brand.textPrimary)
                            .tint(Brand.accent)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                        if url.isEmpty {
                            Text("粘贴软件源地址，须以 http:// 或 https:// 开头")
                                .font(.system(size: 12.5))
                                .foregroundColor(Color(uiColor: .placeholderText))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .padding(.leading, 12)
                                .padding(.trailing, 12)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 44)

                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                        TextField("", text: $name)
                            .font(.system(size: 12.5))
                            .foregroundColor(Brand.textPrimary)
                            .tint(Brand.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                        if name.isEmpty {
                            Text("显示名称（可选，留空用源里的名字）")
                                .font(.system(size: 12.5))
                                .foregroundColor(Color(uiColor: .placeholderText))
                                .padding(.leading, 12)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 44)

                    if let errorText {
                        Text(errorText).font(.system(size: 11.5)).foregroundColor(Brand.red)
                    }

                    PrimaryButton(title: loading ? "解析中…" : "解析并添加",
                                  systemImage: "plus.circle.fill",
                                  enabled: !url.trimmingCharacters(in: .whitespaces).isEmpty && !loading,
                                  loading: loading) {
                        add()
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("添加软件源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
    }

    private func add() {
        var raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.lowercased().hasPrefix("http") { raw = "https://" + raw }
        guard let u = URL(string: raw) else { errorText = "地址格式不正确"; return }
        loading = true
        errorText = nil
        Task {
            do {
                var req = URLRequest(url: u)
                req.timeoutInterval = 15
                let (data, _) = try await URLSession.shared.data(for: req)
                let doc = try JSONDecoder().decode(RepoDocument.self, from: data)
                let host = u.host ?? raw
                let displayName = name.isEmpty ? (doc.name ?? host) : name
                let bundle = doc.bundleId ?? "com.appstore.\(host)"
                if let added = store.add(name: displayName, bundleId: bundle, url: raw, icon: doc.icon ?? "") {
                    state.showToast(.init(text: "已添加 \(added.name)", isError: false))
                    dismiss()
                } else {
                    errorText = "地址格式不正确"
                }
            } catch {
                errorText = "解析失败：\(error.localizedDescription)"
            }
            loading = false
        }
    }
}
// MARK: - 应用详情

@MainActor
struct RepoAppDetailSheet: View {
    let app: RepoApp
    let repoName: String
    var repoURL: String = ""
    var repoLocked: Bool = false
    var unlockURL: String = ""
    var unlocked: Bool? = nil
    var onUnlocked: (() -> Void)? = nil
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var downloader = DownloadCenter.shared
    @State private var downloading = false
    @State private var downloaded = false
    @State private var unlockedApp: RepoApp?
    @State private var activeJobId: String?
    @State private var unlockCode = ""
    @State private var unlocking = false

    private var current: RepoApp { unlockedApp ?? app }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        AppIconBadge(urlString: current.icon, size: 66, baseURL: RepoSourceStore.shared.activeURL)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(current.name).font(.system(size: 16, weight: .semibold)).foregroundColor(Brand.textPrimary)
                            Text("v\(current.version ?? "1.0")  ·  \(repoCategoryName(current.category))")
                                .font(.system(size: 12)).foregroundColor(Brand.textSecond)
                            Text(current.bundleId ?? "")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(Brand.textMuted)
                        }
                        Spacer()
                    }
                    .brandCard()

                    VStack(alignment: .leading, spacing: 10) {
                        InfoRow(label: "来源", value: repoName)
                        InfoRow(label: "大小", value: sizeText)
                        InfoRow(label: "UDID 解锁", value: current.locked ? "需解锁" : (repoLocked ? "源站未解锁" : (unlocked == false ? "可直接下载" : "已解锁")))
                        InfoRow(label: "分类", value: categoryLabel(current.category))
                        InfoRow(label: "需签名", value: (current.requiresSign ?? true) ? "需要（用本机证书签）" : "免签直装")
                        if let d = current.description, !d.isEmpty {
                            Text(d).font(.system(size: 12.5)).foregroundColor(Brand.textSecond).lineSpacing(3)
                        }
                    }
                    .brandCard()

                    if let link = current.url {
                        PrimaryButton(title: downloaded ? "已加入「应用」" : (downloading ? "正在下载…" : "下载到应用（待签名）"),
                                      systemImage: downloaded ? "checkmark.circle.fill" : "arrow.down.circle.fill",
                                      enabled: !downloading && !downloaded,
                                      loading: downloading) {
                            download(app: link)
                        }
                    } else {
                        lockedBlock
                    }
                }
                .padding(18)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("应用详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
            .overlay {
                if let jobID = activeJobId,
                   let job = downloader.jobs.first(where: { $0.id == jobID }) {
                    DownloadProgressOverlay(
                        name: current.name,
                        icon: current.icon,
                        job: job,
                        onPause: {
                            if job.status == "已暂停" {
                                downloader.resume(jobID)
                            } else {
                                downloader.pause(jobID)
                            }
                        },
                        onCancel: {
                            downloader.cancel(jobID)
                            activeJobId = nil
                            downloading = false
                        },
                        onBackground: { activeJobId = nil }
                    )
                }
            }
        }
    }

    /// 源没有给出下载地址：解锁由源站控制，App 不做解锁码登录
    private var lockedBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Brand.orange)
                Text(current.locked ? "该应用需要 UDID 解锁，登记后才能下载" : (repoLocked ? "源站未登记本机 UDID，暂时不能下载" : "该应用没有提供下载地址"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
            }
            Text("解锁码要用当前这个软件源发的码，输入后会把本机 UDID 登记到源站，刷新后即可下载；源站要求网页激活的，可以点下面「去源站网页处理」。")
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
                    redeemUnlockCode()
                }
                .frame(width: 108)
            }

            if let u = URL(string: unlockURL), !unlockURL.isEmpty {
                Button {
                    UIApplication.shared.open(u)
                } label: {
                    Text("去源站网页处理")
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
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    private func redeemUnlockCode() {
        let code = unlockCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let udid = state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            state.showToast(.init(text: "请输入解锁码", isError: true))
            return
        }
        guard !udid.isEmpty else {
            state.showToast(.init(text: "还没有获取到本机 UDID，请先到「我的」获取", isError: true))
            return
        }
        unlocking = true
        Task {
            // 码是哪个源发的就去哪个源兑换：先按当前源地址找它的解锁接口，找不到再回落到本站
            var res = await RepoUnlockService.unlock(repoURL: repoURL, unlockPage: unlockURL, code: code, udid: udid)
            if !res.ok, res.triedAll {
                if let fallback = await RepoUnlockService.localFallback(code: code, udid: udid) {
                    res = fallback
                }
            }
            state.showToast(.init(text: res.message, isError: !res.ok))
            if res.ok {
                unlockCode = ""
                onUnlocked?()
                dismiss()
            }
            unlocking = false
        }
    }

    private func download(app link: String) {
        downloading = true
        Task {
            do {
                try await PendingAppStore.shared.download(from: link,
                                                           name: current.name,
                                                           bundleId: current.bundleId ?? "",
                                                           version: current.version ?? "1.0",
                                                           size: current.size ?? 0,
                                                           icon: current.icon ?? "",
                                                           onStart: { id in activeJobId = id })
                downloaded = true
                activeJobId = nil
                state.showToast(.init(text: "下载完成，已自动导入「应用 · 未签名」", isError: false))
            } catch {
                activeJobId = nil
                let ns = error as NSError
                let text: String
                if ns.code == -999 {
                    text = "已取消下载"
                } else if ns.code == -3003 {
                    text = "下载失败：系统无法创建下载文件（多为旧后台下载缓存冲突或存储空间不足），请重试"
                } else {
                    text = "下载失败：\(error.localizedDescription)"
                }
                state.showToast(.init(text: text, isError: ns.code != -999))
            }
            downloading = false
        }
    }

    private var sizeText: String {
        guard let b = current.size, b > 0 else { return "未知" }
        return String(format: "%.2f MB", Double(b) / 1024.0 / 1024.0)
    }

    private func categoryLabel(_ raw: String?) -> String {
        repoCategoryName(raw)
    }
}

// MARK: - 下载任务面板

@MainActor
struct DownloadTasksSheet: View {
    @ObservedObject private var center = DownloadCenter.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if center.jobs.isEmpty {
                        EmptyStateView(icon: "arrow.down.circle",
                                       title: "暂无下载任务",
                                       subtitle: "在软件源里点应用 → 「下载到应用」，任务会显示在这里")
                            .padding(.top, 40)
                    } else {
                        ForEach(center.jobs) { job in
                            row(job)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 30)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("下载任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空已完成") { center.clearFinished() }
                        .font(.system(size: 13))
                        .foregroundColor(Brand.textSecond)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(medium: true, large: true)
    }

    private func row(_ job: DownloadJob) -> some View {
        HStack(spacing: 12) {
            AppIconBadge(urlString: job.icon.isEmpty ? nil : job.icon, size: 46, baseURL: RepoSourceStore.shared.activeURL)
            VStack(alignment: .leading, spacing: 5) {
                Text(job.name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                Text("\(job.status)\(job.detail.isEmpty ? "" : " · \(job.detail)")")
                    .font(.system(size: 11.5))
                    .foregroundColor(job.status == "失败" ? Brand.red : (job.status == "已完成" ? Brand.green : (job.status == "已取消" ? Brand.textMuted : Brand.textSecond)))
                Text(job.at).font(.system(size: 10.5)).foregroundColor(Brand.textMuted)
                if job.status == "下载中" || job.status == "已暂停" {
                    ProgressView(value: max(0, min(1, job.progress)))
                        .tint(Brand.cyan)
                        .scaleEffect(x: 1, y: 0.6, anchor: .center)
                }
            }
            Spacer(minLength: 0)
            if job.status == "下载中" || job.status == "已暂停" {
                HStack(spacing: 10) {
                    if job.status == "下载中" {
                        Button { center.pause(job.id) } label: {
                            Image(systemName: "pause.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(Brand.cyan)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { center.resume(job.id) } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(Brand.cyan)
                        }
                        .buttonStyle(.plain)
                    }
                    Button { center.cancel(job.id) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(Brand.red)
                    }
                    .buttonStyle(.plain)
                }
            } else if job.status == "已完成" {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green)
            } else if job.status == "已取消" {
                Image(systemName: "xmark.circle.fill").foregroundColor(Brand.textMuted)
            } else {
                Image(systemName: "exclamationmark.circle.fill").foregroundColor(Brand.red)
            }
        }
        .brandCard(radius: 16, padding: 12)
    }
}

/// 软件源下载浮层：圆形进度 + 暂停 / 后台下载
struct DownloadProgressOverlay: View {
    let name: String
    let icon: String?
    let job: DownloadJob
    let onPause: () -> Void
    let onCancel: () -> Void
    let onBackground: () -> Void

    private var percent: Int { Int(max(0, min(1, job.progress)) * 100) }
    private var paused: Bool { job.status == "已暂停" }
    private var failed: Bool { job.status == "失败" }

    var body: some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.28), lineWidth: 5)
                        .frame(width: 92, height: 92)
                    Circle()
                        .trim(from: 0, to: failed ? 0 : max(0.02, min(1, job.progress)))
                        .stroke(failed ? Brand.red : Brand.green,
                                style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .frame(width: 92, height: 92)
                        .rotationEffect(.degrees(-90))
                    AppIconBadge(urlString: icon, size: 72, baseURL: RepoSourceStore.shared.activeURL)
                        .clipShape(Circle())
                }
                .padding(.top, 22)

                Text(failed ? "下载失败" : (paused ? "下载已暂停" : "下载 \(percent)%"))
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                    .padding(.top, 14)

                Text(failed ? job.detail : "下载完成会自动导入应用库，可在「应用 · 未签名」里直接签名")
                    .font(.system(size: 12))
                    .foregroundColor(Brand.textMuted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.horizontal, 22)
                    .padding(.top, 7)

                HStack(spacing: 28) {
                    if !failed {
                        Button(action: onPause) {
                            Text(paused ? "继续下载" : "暂停下载")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(Brand.green)
                        }
                        .buttonStyle(.plain)
                    }
                    if !failed {
                        Button(action: onCancel) {
                            Text("取消下载")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(Brand.red)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: onBackground) {
                        Text(failed ? "关闭" : "后台下载")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Brand.green)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 20)
                .padding(.bottom, 18)
            }
            .frame(width: 300)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color.white.opacity(0.55))
                    )
            )
            .shadow(color: .black.opacity(0.18), radius: 30, y: 12)
        }
    }
}


// MARK: - 下拉刷新（原生 UIRefreshControl，兼容 iOS 15 与 16 的 ScrollView）

private struct RefreshBridge: UIViewRepresentable {
    var tintColor: UIColor
    var isRefreshing: Bool
    var action: () -> Void

    func makeUIView(context: Context) -> RefreshBridgeView {
        let view = RefreshBridgeView()
        view.refreshTint = tintColor
        view.action = action
        return view
    }

    func updateUIView(_ uiView: RefreshBridgeView, context: Context) {
        uiView.refreshTint = tintColor
        uiView.action = action
        uiView.attach()
        if !isRefreshing {
            uiView.endRefreshing()
        }
    }
}

/// 放在 ScrollView 内容最顶部的透明视图，向上找到背后的 UIScrollView 并挂一个原生下拉刷新控件
final class RefreshBridgeView: UIView {
    var refreshTint: UIColor = .gray
    var action: (() -> Void)?

    private weak var control: UIRefreshControl?
    private weak var scrollView: UIScrollView?
    private var attempts = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { attach() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if scrollView == nil { attach() }
    }

    func attach() {
        if let sv = scrollView, let c = control, sv.refreshControl === c {
            c.tintColor = refreshTint
            return
        }
        guard window != nil else {
            retryLater()
            return
        }
        var node: UIView? = superview
        while let current = node {
            if let sv = current as? UIScrollView {
                let refresh = UIRefreshControl()
                refresh.tintColor = refreshTint
                refresh.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
                // 内容不满一屏时也要能下拉
                sv.alwaysBounceVertical = true
                sv.refreshControl = refresh
                control = refresh
                scrollView = sv
                return
            }
            node = current.superview
        }
        retryLater()
    }

    private func retryLater() {
        attempts += 1
        guard attempts <= 40 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.window != nil else { return }
            self.attach()
        }
    }

    @objc private func handleRefresh() {
        action?()
    }

    func endRefreshing() {
        control?.endRefreshing()
    }
}

// MARK: - 软件源解锁码兑换

/// 解锁码属于发码的那个源，必须找源站兑换。
/// 各家源接口路径不统一，这里按「当前源地址 → 源站常见解锁接口」逐个试，只认成功的那次。
enum RepoUnlockService {
    struct Result {
        var ok: Bool
        var message: String
        /// 所有地址都没给出可识别的回应（超时 / 404 / HTML），可以回落到本站接口再试一次
        var triedAll: Bool = false
    }

    static func unlock(repoURL: String, unlockPage: String, code: String, udid: String) async -> Result {
        var origins: [String] = []
        func addOrigin(_ s: String) {
            guard let u = URL(string: s), let scheme = u.scheme, let host = u.host, !host.isEmpty else { return }
            var o = "\(scheme)://\(host)"
            if let p = u.port { o += ":\(p)" }
            if !origins.contains(o) { origins.append(o) }
        }
        addOrigin(repoURL)
        addOrigin(unlockPage)

        var lastMessage = ""

        // ① 轻松签系软件源的标准做法：GET 源地址?code=xxx&udid=xxx
        //    大多数第三方源（含 wx.xy88.shop 这类）只认这一种，POST 一律返回锁住的源
        var pages: [String] = []
        for s in [unlockPage, repoURL] where s.hasPrefix("http://") || s.hasPrefix("https://") {
            if !pages.contains(s) { pages.append(s) }
        }
        for page in pages.prefix(2) {
            guard let u = withQuery(page, ["code": code, "udid": udid]),
                  let r = await send(u, code: code, udid: udid, form: false, method: "GET"),
                  r.known else { continue }
            if r.ok { return Result(ok: true, message: r.message.isEmpty ? "解锁成功，正在刷新软件源" : r.message) }
            if !r.message.isEmpty { return Result(ok: false, message: r.message) }
        }

        var endpoints: [String] = []
        if unlockPage.hasPrefix("http://") || unlockPage.hasPrefix("https://") {
            endpoints.append(unlockPage)
        }
        for o in origins {
            for p in ["/api/v1/appstore/unlock", "/appstore/unlock", "/api/appstore/unlock", "/api/unlock"] {
                let e = o + p
                if !endpoints.contains(e) { endpoints.append(e) }
            }
        }

        for e in endpoints.prefix(10) {
            for form in [false, true] {
                guard let r = await send(e, code: code, udid: udid, form: form) else { continue }
                if r.ok {
                    return Result(ok: true, message: r.message.isEmpty ? "解锁成功，正在刷新软件源" : r.message)
                }
                if !r.message.isEmpty { lastMessage = r.message }
                if r.known { break }   // 源站已经明确拒绝，换写法重试同一地址没意义
            }
        }
        let msg = lastMessage.isEmpty
            ? "这个解锁码没有被源站接受：可能不是该软件源的码，或源站要求到网页上绑定设备。可以点「去源站网页处理」登记后再刷新。"
            : lastMessage
        return Result(ok: false, message: msg, triedAll: lastMessage.isEmpty)
    }

    /// 在地址后面追加查询参数（保留原有参数）
    private static func withQuery(_ base: String, _ items: [String: String]) -> String? {
        guard var comps = URLComponents(string: base) else { return nil }
        var q = comps.queryItems ?? []
        for (k, v) in items {
            q.removeAll { $0.name == k }
            q.append(URLQueryItem(name: k, value: v))
        }
        comps.queryItems = q
        return comps.url?.absoluteString
    }

    /// 兜底：本站后台发的码（当前源也是本站时）
    static func localFallback(code: String, udid: String) async -> Result? {
        do {
            let res: UnlockCodeResult = try await APIClient.shared.post(
                "/api/v1/appstore/unlock",
                body: ["code": code, "udid": udid]
            )
            return Result(ok: res.ok, message: res.message)
        } catch {
            return nil
        }
    }

    private static func send(_ urlString: String, code: String, udid: String, form: Bool, method: String = "POST") async -> (ok: Bool, message: String, known: Bool)? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 10
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if method == "POST" {
            if form {
                req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
                req.httpBody = "code=\(esc(code))&udid=\(esc(udid))".data(using: .utf8)
            } else {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code, "udid": udid])
            }
        }
        guard let result = try? await URLSession.shared.data(for: req) else { return nil }
        let data = result.0
        let resp = result.1
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            // 源的「锁住的整份文档」：apps 里有 downloadURL 才算真的解锁了
            if let apps = obj["apps"] as? [[String: Any]] {
                let unlocked = apps.contains { a in
                    if let d = a["downloadURL"] as? String, !d.isEmpty { return true }
                    if let l = a["lock"] as? String, l == "0" { return true }
                    if let l = a["lock"] as? Int, l == 0 { return true }
                    return false
                }
                if unlocked { return (true, "解锁成功，正在刷新软件源", true) }
                return (false, "源站还没有把这台设备放行：确认解锁码是本源发的、且已绑定当前 UDID，再点一次刷新", true)
            }
            // 小 JSON 回执：{code:0,msg:"解锁码不存在"} 这种，按中文提示判成败
            if let m = ((obj["msg"] as? String) ?? (obj["message"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines),
               !m.isEmpty, m.count <= 60 {
                let failWords = ["不存在", "无效", "错误", "过期", "已使用", "未授权", "失败", "不匹配"]
                let okWords = ["成功", "已解锁", "已授权", "有效期"]
                if failWords.contains(where: m.contains) { return (false, m, true) }
                if okWords.contains(where: m.contains) { return (true, m, true) }
            }
            var ok = false
            var known = false
            var msg = ""
            if let b = obj["ok"] as? Bool { ok = b; known = true }
            if let b = obj["success"] as? Bool { ok = b; known = true }
            if let b = obj["unlocked"] as? Bool { ok = b; known = true }
            if let n = obj["code"] as? Int, !known { ok = (n == 0); known = true }
            if let s = obj["message"] as? String, !s.isEmpty { msg = s }
            if let s = obj["msg"] as? String, !s.isEmpty, msg.isEmpty { msg = s }
            if let d = obj["data"] as? [String: Any] {
                if let b = d["ok"] as? Bool { ok = b; known = true }
                if let s = d["message"] as? String, msg.isEmpty { msg = s }
            }
            if known, status < 500 {
                return (ok, msg, true)
            }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        if status == 200 {
            if text.contains("解锁成功") || text.contains("已解锁") { return (true, "解锁成功", true) }
            if text.contains("解锁码") && (text.contains("无效") || text.contains("不存在") || text.contains("已使用")) {
                return (false, "", true)
            }
        }
        return nil
    }

    private static func esc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}