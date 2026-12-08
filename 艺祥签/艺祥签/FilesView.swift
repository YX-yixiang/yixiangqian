//
//  FilesView.swift
//  艺祥签
//
//  文件页：导入的文件 / 下载的 IPA / 已签名的 IPA / 导入的证书 / 插件 / 回收站
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - 文件夹

enum FileFolder: String, CaseIterable, Identifiable {
    case imported, downloaded, extracted, appIcons, signed, certs, tweaks, trash
    var id: String { rawValue }

    var title: String {
        switch self {
        case .imported:   return "导入的文件"
        case .downloaded: return "下载的 IPA"
        case .extracted:  return "解压的应用"
        case .appIcons:   return "应用图标"
        case .signed:     return "已签名的 IPA"
        case .certs:      return "导入的证书"
        case .tweaks:     return "Tweaks"
        case .trash:      return "回收站"
        }
    }

    var icon: String {
        switch self {
        case .certs: return "checkmark.seal.fill"
        case .trash: return "trash.fill"
        case .extracted: return "shippingbox.fill"
        case .appIcons: return "app.badge.fill"
        default:     return "folder.fill"
        }
    }
}

// MARK: - 一行

struct FileEntry: Identifiable {
    enum Kind {
        case pending(PendingApp)
        case plugin(PluginFile)
        case cert(LocalCert)
        case plain(URL)
        case folder(URL)
        case trashed(TrashItem)
    }

    var id: String
    var name: String
    var type: String
    var size: Int
    var date: String
    var kind: Kind
    /// 解包目录用它显示应用自己的图标（对齐芒果签的文件夹图标做法）
    var iconPath: String = ""
}

// MARK: - 文件页

struct FilesView: View {
    @ObservedObject private var palette = Palette.shared
    @EnvironmentObject private var state: AppState
    @ObservedObject private var pending = PendingAppStore.shared
    @ObservedObject private var plugins = PluginStore.shared
    @ObservedObject private var certs = LocalCertStore.shared
    @ObservedObject private var trash = TrashStore.shared

    private enum ImportTarget { case ipa, plugin, anyFile }

    @State private var showCertImport = false

    var body: some View {
        AppNavigation {
            VStack(spacing: 0) {
                topBar
                columnHeader(total: totalCount)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        ForEach(FileFolder.allCases) { folder in
                            NavigationLink {
                                FolderDetailView(folder: folder)
                                    .environmentObject(state)
                            } label: {
                                folderCard(folder)
                            }
                            .buttonStyle(.plain)
                        }

                        Text("导入的 IPA 会进「应用」页等待签名；签好的包、下载的包、证书都留在这台设备里。")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(3)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationBarHidden(true)
            .task { await PendingAppStore.shared.refreshSizesFromDisk() }
            .sheet(isPresented: $showCertImport) {
                ImportCertSheet().environmentObject(state)
            }
        }
    }

    private var totalCount: Int {
        importedEntries.count + downloadedEntries.count + signedEntries.count
            + extractedEntries.count + AppIconLibrary.list().count
            + certs.items.count + plugins.items.count + trash.items.count
    }

    // MARK: 顶部

    private var topBar: some View {
        ZStack {
            Text("文件")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Brand.textPrimary)

            HStack {
                Spacer()
                Menu {
                    Button { startImport(.ipa) } label: { Label("导入 IPA", systemImage: "square.and.arrow.down") }
                    Button { startImport(.plugin) } label: { Label("导入插件 / Tweaks", systemImage: "puzzlepiece.extension") }
                    Button { showCertImport = true } label: { Label("导入证书", systemImage: "checkmark.seal") }
                    Button { startImport(.anyFile) } label: { Label("导入其它文件", systemImage: "doc") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Brand.accent))
                }
            }
            .padding(.trailing, 16)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func columnHeader(total: Int) -> some View {
        HStack(spacing: 8) {
            Text("类型").frame(width: 46, alignment: .leading)
            Text("名称").frame(maxWidth: .infinity, alignment: .leading)
            Text("大小").frame(width: 58, alignment: .trailing)
            Text("修改时间").frame(width: 88, alignment: .trailing)
            Text("\(total)项")
                .frame(width: 40, alignment: .trailing)
                .foregroundColor(Brand.textSecond)
        }
        .font(.system(size: 11))
        .foregroundColor(Brand.textMuted)
        .padding(.horizontal, 26)
        .padding(.bottom, 6)
    }

    private func folderCard(_ folder: FileFolder) -> some View {
        HStack(spacing: 14) {
            folderIcon(folder)
            VStack(alignment: .leading, spacing: 3) {
                Text(folder.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text(subtitle(of: folder))
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Brand.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private func folderIcon(_ folder: FileFolder) -> some View {
        if folder == .trash {
            Image(systemName: "trash.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(Brand.accent)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.cardLight)
                )
        } else if folder == .certs {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.accent)
                )
        } else {
            Image(systemName: "folder.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.accent.opacity(0.9))
                )
        }
    }

    private func subtitle(of folder: FileFolder) -> String {
        switch folder {
        case .imported:
            let n = importedEntries.count
            return n == 0 ? "从「文件」里导入的杂项文件" : "\(n) 项 · 本地导入"
        case .downloaded:
            let n = downloadedEntries.count
            return n == 0 ? "从软件源下载的安装包" : "\(n) 项 · 来自软件源"
        case .extracted:
            let n = extractedEntries.count
            return n == 0 ? "下载 / 导入后自动解包，可进去看包内文件" : "\(n) 个 · 点进去翻包内文件"
        case .appIcons:
            let n = AppIconLibrary.list().count
            return n == 0 ? "每个应用的图标单独存这里" : "\(n) 张 · 可预览 / 存相册"
        case .signed:
            let n = signedEntries.count
            return n == 0 ? "已签名 IPA 存放目录" : "\(n) 项 · 可直接安装"
        case .certs:
            let n = certs.items.count
            return n == 0 ? "p12 与描述文件，只存在本机" : "\(n) 张 · 仅本机可见"
        case .tweaks:
            let n = plugins.items.count
            return n == 0 ? "dylib / deb / zip 插件" : "\(n) 项 · 签名时可注入"
        case .trash:
            let n = trash.items.count
            return n == 0 ? "删除的文件会先放这里" : "\(n) 项 · 可恢复"
        }
    }

    // MARK: 导入

    private func startImport(_ t: ImportTarget) {
        FilePickerCoordinator.present([.item]) { url in
            guard let url else { return }
            handleImport(url, target: t)
        }
    }

    private func handleImport(_ raw: URL, target: ImportTarget) {
        do {
            let staged = try FileInbox.stage(raw)
            switch target {
            case .ipa:
                if staged.pathExtension.lowercased() == "zip", try unpackArchive(staged) {
                    try? FileManager.default.removeItem(at: staged)
                    return
                }
                guard staged.pathExtension.lowercased() == "ipa" else {
                    state.showToast(.init(text: "请选择 .ipa 文件", isError: true))
                    return
                }
                let size = FileInbox.size(of: staged)
                try PendingAppStore.shared.add(fileURL: staged, name: raw.deletingPathExtension().lastPathComponent,
                                               bundleId: "", version: "1.0", size: size, icon: "", origin: "local")
                try? FileManager.default.removeItem(at: staged)
                state.showToast(.init(text: "已加入「应用」，点「签名」开始", isError: false))
            case .plugin:
                try PluginStore.shared.add(fileURL: staged)
                try? FileManager.default.removeItem(at: staged)
                state.showToast(.init(text: "插件已保存到 Tweaks", isError: false))
            case .anyFile:
                // 压缩包先拆开看看：证书包（p12 + 描述文件）进证书库，IPA 进应用库
                if staged.pathExtension.lowercased() == "zip", try unpackArchive(staged) {
                    try? FileManager.default.removeItem(at: staged)
                    return
                }
                try FileInbox.moveToImported(staged, name: raw.lastPathComponent)
                state.showToast(.init(text: "已保存到「导入的文件」", isError: false))
            }
        } catch {
            state.showToast(.init(text: "导入失败：\(error.localizedDescription)", isError: true))
        }
    }

    /// 导入的压缩包自动拆包：证书包自动进证书库，IPA 自动进应用库，不再当普通文件扔着
    private func unpackArchive(_ zip: URL) throws -> Bool {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("unpack-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard yxq_unzip(zip.path, dir.path) == 0 else { return false }

        var p12: URL?
        var prov: URL?
        var ipa: URL?
        if let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) {
            for case let u as URL in en {
                switch u.pathExtension.lowercased() {
                case "p12": if p12 == nil { p12 = u }
                case "mobileprovision": if prov == nil { prov = u }
                case "ipa": if ipa == nil { ipa = u }
                default: break
                }
            }
        }

        if let p12, let prov {
            askCertPassword(p12: p12, prov: prov)
            return true
        }
        if let ipa {
            try PendingAppStore.shared.add(fileURL: ipa,
                                           name: ipa.deletingPathExtension().lastPathComponent,
                                           bundleId: "", version: "1.0",
                                           size: FileInbox.size(of: ipa), icon: "", origin: "local")
            state.showToast(.init(text: "压缩包里的 IPA 已加入「应用」", isError: false))
            return true
        }
        return false
    }

    private func askCertPassword(p12: URL, prov: URL) {
        guard let top = InstallLogPresenter.topViewController() else { return }
        let alert = UIAlertController(
            title: "证书密码",
            message: "压缩包里找到了 p12 和描述文件，输入 p12 密码后直接导入证书库（留空按 1 试）",
            preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "p12 密码" }
        alert.addAction(UIAlertAction(title: "导入", style: .default) { _ in
            let pw = alert.textFields?.first?.text ?? ""
            do {
                let cert = try LocalCertStore.shared.importCert(p12: p12, prov: prov,
                                                                password: pw.isEmpty ? "1" : pw)
                self.state.showToast(.init(text: "证书已导入：\(cert.name)", isError: false))
            } catch {
                self.state.showToast(.init(text: "导入失败：\(error.localizedDescription)", isError: true))
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        top.present(alert, animated: true)
    }

    // MARK: 数据

    private var importedEntries: [FileEntry] {
        var rows: [FileEntry] = pending.items.filter { ($0.origin ?? "local") != "download" }.map { app in
            FileEntry(id: "p-\(app.id)", name: app.name, type: "IPA", size: app.size,
                      date: app.addedAt, kind: .pending(app))
        }
        rows += FileInbox.listImported().map { url in
            FileEntry(id: "f-\(url.lastPathComponent)", name: url.lastPathComponent,
                      type: url.pathExtension.uppercased(), size: FileInbox.size(of: url),
                      date: FileInbox.dateText(of: url), kind: .plain(url))
        }
        return rows
    }

    private var downloadedEntries: [FileEntry] {
        pending.items.filter { ($0.origin ?? "local") == "download" }.map { app in
            FileEntry(id: "p-\(app.id)", name: app.name, type: "IPA", size: app.size,
                      date: app.addedAt, kind: .pending(app))
        }
    }

    private var signedEntries: [FileEntry] {
        FileInbox.listSigned().map { url in
            FileEntry(id: "s-\(url.lastPathComponent)", name: url.lastPathComponent,
                      type: "IPA", size: FileInbox.size(of: url),
                      date: FileInbox.dateText(of: url), kind: .plain(url))
        }
    }

    /// 解压后的应用：每个 IPA 对应一个解包目录，点进去直接翻 Payload 里的文件
    private var extractedEntries: [FileEntry] {
        pending.items.map { app in
            let ipa = pending.url(for: app)
            if let dir = WorkspaceCache.readyDir(for: ipa) {
                return FileEntry(id: "x-\(app.id)", name: app.name, type: "已解压 · 可浏览",
                                 size: app.size, date: app.addedAt, kind: .folder(dir),
                                 iconPath: app.iconPath ?? app.icon)
            }
            return FileEntry(id: "x-\(app.id)", name: app.name, type: "未解压 · 点右上解包",
                             size: app.size, date: app.addedAt, kind: .pending(app))
        }
    }
}

// MARK: - 文件夹详情

struct FolderDetailView: View {
    @EnvironmentObject private var state: AppState
    let folder: FileFolder

    @ObservedObject private var pending = PendingAppStore.shared
    @ObservedObject private var plugins = PluginStore.shared
    @ObservedObject private var certs = LocalCertStore.shared
    @ObservedObject private var trash = TrashStore.shared

    @State private var showCertImport = false
    @State private var confirmPurge: TrashItem?
    @State private var confirmEmpty = false
    @State private var browse: BrowseTarget?
    @State private var unpacking = false

    var body: some View {
        VStack(spacing: 0) {
            header
            if entries.isEmpty {
                Spacer()
                EmptyStateView(icon: emptyIcon, title: "这里还是空的", subtitle: emptyHint)
                Spacer()
            } else {
                List {
                    ForEach(entries) { e in
                        row(e)
                            .contentShape(Rectangle())
                            .onTapGesture { open(e) }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .swipeActions(edge: .trailing, allowsFullSwipe: folder != .trash) {
                                if folder == .trash {
                                    Button(role: .destructive) { confirmPurge = trashItem(e) } label: {
                                        Label("彻底删除", systemImage: "trash.slash")
                                    }
                                    Button { restore(e) } label: {
                                        Label("恢复", systemImage: "arrow.uturn.backward")
                                    }
                                    .tint(Brand.accent)
                                } else {
                                    Button(role: .destructive) { delete(e) } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .yxqHideScrollBackground()
            }
        }
        .background(Brand.bgGradient.ignoresSafeArea())
        .navigationTitle(folder.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if folder == .certs {
                    Button("导入证书") { showCertImport = true }.foregroundColor(Brand.accent)
                } else if folder == .trash && !trash.items.isEmpty {
                    Button("清空") { confirmEmpty = true }.foregroundColor(Brand.red)
                } else if folder == .imported || folder == .tweaks {
                    Button("导入") { pickFile() }.foregroundColor(Brand.accent)
                } else if folder == .extracted && !pending.items.isEmpty {
                    Button(unpacking ? "解包中…" : "全部解包") { unpackAll() }
                        .foregroundColor(Brand.accent)
                        .disabled(unpacking)
                }
            }
        }

        .sheet(isPresented: $showCertImport) {
            ImportCertSheet().environmentObject(state)
        }
        .sheet(item: $browse) { t in
            FolderBrowserSheet(target: t)
        }
        .alert("彻底删除？", isPresented: Binding(get: { confirmPurge != nil }, set: { if !$0 { confirmPurge = nil } })) {
            Button("删除", role: .destructive) {
                if let item = confirmPurge { trash.purge(item) }
                confirmPurge = nil
            }
            Button("取消", role: .cancel) { confirmPurge = nil }
        } message: {
            Text("这会从设备上永久删除，不进回收站。")
        }
        .alert("清空回收站？", isPresented: $confirmEmpty) {
            Button("清空", role: .destructive) { trash.purgeAll() }
            Button("取消", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("类型").frame(width: 46, alignment: .leading)
            Text("名称").frame(maxWidth: .infinity, alignment: .leading)
            Text("大小").frame(width: 58, alignment: .trailing)
            Text("时间").frame(width: 88, alignment: .trailing)
        }
        .font(.system(size: 11))
        .foregroundColor(Brand.textMuted)
        .padding(.horizontal, 26)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private var emptyIcon: String {
        switch folder {
        case .certs: return "checkmark.seal"
        case .trash: return "trash"
        case .extracted: return "shippingbox"
        case .appIcons: return "app.badge"
        default:      return "folder"
        }
    }

    private var emptyHint: String {
        switch folder {
        case .imported:   return "在文件页右上「⋯」里点「导入其它文件」"
        case .downloaded: return "在软件源里点应用 → 下载到应用"
        case .extracted:  return "下载或导入 IPA 后会自动解包；也可点右上「全部解包」"
        case .appIcons:   return "导入 / 下载应用时会自动把图标存到这里"
        case .signed:     return "在应用页签名成功后，IPA 会出现在这里"
        case .certs:      return "点右上「导入证书」，选 .p12 和 .mobileprovision"
        case .tweaks:     return "点右上「导入」选择 dylib / deb / zip"
        case .trash:      return "左滑删除的文件会先放到回收站"
        }
    }

    // MARK: 行

    private func row(_ e: FileEntry) -> some View {
        HStack(spacing: 8) {
            icon(for: e)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.name)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                Text(e.type)
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(FileInbox.human(e.size))
                .font(.system(size: 11))
                .foregroundColor(Brand.textSecond)
                .frame(width: 58, alignment: .trailing)
            Text(e.date)
                .font(.system(size: 10.5))
                .foregroundColor(Brand.textMuted)
                .frame(width: 88, alignment: .trailing)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private func icon(for e: FileEntry) -> some View {
        switch e.kind {
        case .pending(let app):
            PendingIconBadge(app: app, size: 34)
        case .plugin:
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.system(size: 15)).foregroundColor(Brand.orange)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(Brand.orange.opacity(0.15)))
        case .cert:
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 15)).foregroundColor(Brand.green)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(Brand.green.opacity(0.15)))
        case .plain(let u):
            if FolderBrowserView.isImage(u), let img = UIImage(contentsOfFile: u.path) {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "doc.fill")
                    .font(.system(size: 15)).foregroundColor(Brand.textSecond)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Brand.cardLight))
            }
        case .folder:
            if !e.iconPath.isEmpty, FileManager.default.fileExists(atPath: e.iconPath),
               let img = UIImage(contentsOfFile: e.iconPath) {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 15)).foregroundColor(Brand.accent)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Brand.accent.opacity(0.15)))
            }
        case .trashed:
            Image(systemName: "trash.fill")
                .font(.system(size: 15)).foregroundColor(Brand.textMuted)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(Brand.cardLight))
        }
    }

    // MARK: 数据

    private var entries: [FileEntry] {
        switch folder {
        case .imported:
            var rows: [FileEntry] = pending.items.filter { ($0.origin ?? "local") != "download" }.map {
                FileEntry(id: "p-\($0.id)", name: $0.name, type: "IPA", size: $0.size, date: $0.addedAt, kind: .pending($0))
            }
            rows += FileInbox.listImported().map {
                FileEntry(id: "f-\($0.lastPathComponent)", name: $0.lastPathComponent,
                          type: $0.pathExtension.uppercased(), size: FileInbox.size(of: $0),
                          date: FileInbox.dateText(of: $0), kind: .plain($0))
            }
            return rows
        case .downloaded:
            return pending.items.filter { ($0.origin ?? "local") == "download" }.map {
                FileEntry(id: "p-\($0.id)", name: $0.name, type: "IPA", size: $0.size, date: $0.addedAt, kind: .pending($0))
            }
        case .extracted:
            return pending.items.map { app in
                let ipa = pending.url(for: app)
                if let dir = WorkspaceCache.readyDir(for: ipa) {
                    return FileEntry(id: "x-\(app.id)", name: app.name, type: "已解压 · 可浏览",
                                     size: app.size, date: app.addedAt, kind: .folder(dir),
                                     iconPath: app.iconPath ?? app.icon)
                }
                return FileEntry(id: "x-\(app.id)", name: app.name, type: "未解压 · 点右上解包",
                                 size: app.size, date: app.addedAt, kind: .pending(app))
            }
        case .appIcons:
            return AppIconLibrary.list().map {
                FileEntry(id: "i-\($0.lastPathComponent)", name: $0.deletingPathExtension().lastPathComponent,
                          type: "图标 PNG", size: FileInbox.size(of: $0),
                          date: FileInbox.dateText(of: $0), kind: .plain($0))
            }
        case .signed:
            return FileInbox.listSigned().map {
                FileEntry(id: "s-\($0.lastPathComponent)", name: $0.lastPathComponent, type: "IPA",
                          size: FileInbox.size(of: $0), date: FileInbox.dateText(of: $0), kind: .plain($0))
            }
        case .certs:
            return certs.items.map {
                FileEntry(id: "c-\($0.id)", name: $0.name, type: $0.hasProfile ? "P12+描述文件" : "P12",
                          size: FileInbox.size(ofPath: $0.p12Resolved),
                          date: $0.expireAt.isEmpty ? "—" : String($0.expireAt.prefix(10)), kind: .cert($0))
            }
        case .tweaks:
            return plugins.items.map {
                FileEntry(id: "k-\($0.id)", name: $0.name, type: ($0.name as NSString).pathExtension.uppercased(),
                          size: $0.size, date: $0.addedAt, kind: .plugin($0))
            }
        case .trash:
            return trash.items.map {
                FileEntry(id: "t-\($0.id)", name: $0.name, type: $0.kindLabel, size: $0.size,
                          date: $0.deletedAt, kind: .trashed($0))
            }
        }
    }

    private func pickFile() {
        FilePickerCoordinator.present([.item]) { url in
            guard let url else { return }
            do {
                let staged = try FileInbox.stage(url)
                if folder == .imported {
                    try FileInbox.moveToImported(staged, name: url.lastPathComponent)
                    state.showToast(.init(text: "已导入", isError: false))
                } else {
                    try PluginStore.shared.add(fileURL: staged)
                    try? FileManager.default.removeItem(at: staged)
                    state.showToast(.init(text: "插件已保存", isError: false))
                }
            } catch {
                state.showToast(.init(text: "导入失败：\(error.localizedDescription)", isError: true))
            }
        }
    }

    private func trashItem(_ e: FileEntry) -> TrashItem? {
        if case .trashed(let t) = e.kind { return t }
        return nil
    }

    // MARK: 删除 / 恢复

    private func delete(_ e: FileEntry) {
        if folder == .appIcons, case .plain(let u) = e.kind {
            AppIconLibrary.remove(u)
            state.showToast(.init(text: "图标已删除", isError: false))
            return
        }
        switch e.kind {
        case .pending(let app):
            let url = pending.url(for: app)
            if let payload = try? JSONEncoder().encode(app) {
                _ = trash.move([url], kind: "pending", payload: payload, name: app.name)
            }
            pending.remove(app)
        case .plugin(let p):
            let url = plugins.dir.appendingPathComponent(p.fileName)
            if let payload = try? JSONEncoder().encode(p) {
                _ = trash.move([url], kind: "plugin", payload: payload, name: p.name)
            }
            plugins.remove(p)
        case .cert(let c):
            var urls: [URL] = []
            if !c.p12Resolved.isEmpty { urls.append(URL(fileURLWithPath: c.p12Resolved)) }
            if !c.provResolved.isEmpty { urls.append(URL(fileURLWithPath: c.provResolved)) }
            if let payload = try? JSONEncoder().encode(c) {
                _ = trash.move(urls, kind: "cert", payload: payload, name: c.name)
            }
            LocalCertStore.shared.remove(c)
        case .plain(let url):
            let kind = folder == .signed ? "signed" : "imported"
            _ = trash.move([url], kind: kind, payload: nil, name: url.lastPathComponent)
        case .folder(let url):
            // 解包目录只是 IPA 的副本，直接删掉不影响原包，也不进回收站
            try? FileManager.default.removeItem(at: url)
            state.showToast(.init(text: "已删除解包目录，原 IPA 还在", isError: false))
            return
        case .trashed:
            break
        }
        state.showToast(.init(text: "已移到回收站", isError: false))
    }

    // MARK: 点开浏览

    private func open(_ e: FileEntry) {
        switch e.kind {
        case .folder(let url):
            browse = BrowseTarget(url: url, title: e.name)
        case .plain(let url):
            if FolderBrowserView.isDir(url) {
                browse = BrowseTarget(url: url, title: e.name)
            } else {
                browse = BrowseTarget(url: url, title: url.lastPathComponent)
            }
        case .pending(let app):
            if folder == .extracted {
                unpackOne(app)
            }
        default:
            break
        }
    }

    private func unpackOne(_ app: PendingApp) {
        guard !unpacking else { return }
        unpacking = true
        let ipa = pending.url(for: app)
        Task {
            let ok = await Task.detached(priority: .userInitiated) { WorkspaceCache.prepare(ipa) }.value
            unpacking = false
            if ok, let dir = WorkspaceCache.readyDir(for: ipa) {
                browse = BrowseTarget(url: dir, title: app.name)
            } else {
                state.showToast(.init(text: "解包失败：包可能损坏或空间不足", isError: true))
            }
        }
    }

    private func unpackAll() {
        guard !unpacking else { return }
        unpacking = true
        let urls = pending.items.map { pending.url(for: $0) }
        Task {
            let n = await Task.detached(priority: .utility) { () -> Int in
                var ok = 0
                for u in urls where WorkspaceCache.prepare(u) { ok += 1 }
                return ok
            }.value
            unpacking = false
            state.showToast(.init(text: "已解包 \(n) / \(urls.count) 个应用", isError: n == 0))
        }
    }

    private func restore(_ e: FileEntry) {
        guard case .trashed(let item) = e.kind else { return }
        do {
            try trash.restore(item)
            state.showToast(.init(text: "已恢复", isError: false))
        } catch {
            state.showToast(.init(text: "恢复失败：\(error.localizedDescription)", isError: true))
        }
    }
}

// MARK: - 回收站

struct TrashItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var files: [String]
    var kind: String
    var payload: String?
    var size: Int
    var deletedAt: String

    var kindLabel: String {
        switch kind {
        case "pending":  return "导入的 IPA"
        case "plugin":   return "插件"
        case "cert":     return "证书"
        case "signed":   return "已签名的 IPA"
        default:         return "文件"
        }
    }
}

@MainActor
final class TrashStore: ObservableObject {
    static let shared = TrashStore()

    private let key = "yxq.trash"
    @Published var items: [TrashItem] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([TrashItem].self, from: data) {
            items = list
        }
    }

    var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Trash", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @discardableResult
    func move(_ urls: [URL], kind: String, payload: Data?, name: String) -> TrashItem? {
        var stored: [String] = []
        var total = 0
        for u in urls where FileManager.default.fileExists(atPath: u.path) {
            let ext = u.pathExtension
            let n = UUID().uuidString + (ext.isEmpty ? "" : ".\(ext)")
            let dst = dir.appendingPathComponent(n)
            do {
                try FileManager.default.moveItem(at: u, to: dst)
                stored.append(n)
                total += FileInbox.size(of: dst)
            } catch {
                return nil
            }
        }
        guard !stored.isEmpty else { return nil }
        let item = TrashItem(id: UUID().uuidString, name: name,
                             files: stored, kind: kind,
                             payload: payload.flatMap { String(data: $0, encoding: .utf8) },
                             size: total, deletedAt: nowText())
        items.insert(item, at: 0)
        persist()
        return item
    }

    func restore(_ item: TrashItem) throws {
        let dstDir = targetDir(for: item.kind)
        try? FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)
        var restored: [String: String] = [:]   // 回收站文件名 -> 还原后的绝对路径
        for n in item.files {
            let src = dir.appendingPathComponent(n)
            let dst = dstDir.appendingPathComponent(n)
            if FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.removeItem(at: dst)
            }
            if FileManager.default.fileExists(atPath: src.path) {
                try FileManager.default.moveItem(at: src, to: dst)
                restored[n] = dst.path
            }
        }
        switch item.kind {
        case "pending":
            if let s = item.payload,
               var app = try? JSONDecoder().decode(PendingApp.self, from: Data(s.utf8)),
               let fileName = restored.keys.first {
                app.fileName = fileName
                PendingAppStore.shared.restore(app)
            }
        case "plugin":
            if let s = item.payload,
               var p = try? JSONDecoder().decode(PluginFile.self, from: Data(s.utf8)),
               let fileName = restored.keys.first {
                p.fileName = fileName
                PluginStore.shared.restore(p)
            }
        case "cert":
            if let s = item.payload,
               var c = try? JSONDecoder().decode(LocalCert.self, from: Data(s.utf8)) {
                if let p12 = restored.first(where: { $0.key.hasSuffix(".p12") }) {
                    c.p12Path = "Certs/" + (p12.value as NSString).lastPathComponent
                }
                if let prov = restored.first(where: { $0.key.hasSuffix(".mobileprovision") }) {
                    c.provPath = "Certs/" + (prov.value as NSString).lastPathComponent
                }
                LocalCertStore.shared.restore(c)
            }
        default:
            break
        }
        items.removeAll { $0.id == item.id }
        persist()
    }

    func purge(_ item: TrashItem) {
        for n in item.files {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
        }
        items.removeAll { $0.id == item.id }
        persist()
    }

    func purgeAll() {
        for item in items { purge(item) }
    }

    private func targetDir(for kind: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        switch kind {
        case "pending":  return base.appendingPathComponent("Pending", isDirectory: true)
        case "plugin":   return base.appendingPathComponent("Plugins", isDirectory: true)
        case "cert":     return base.appendingPathComponent("Certs", isDirectory: true)
        case "signed":   return base.appendingPathComponent("Signed", isDirectory: true)
        default:         return base.appendingPathComponent("Imported", isDirectory: true)
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 文件读写工具

enum FileInbox {
    static var importedDir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Imported", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static var signedDir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Signed", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 把系统文件选择器返回的 URL 复制到沙盒临时目录（先申请安全作用域）
    static func stage(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent("yxq-in-\(UUID().uuidString)" + (ext.isEmpty ? "" : ".\(ext)"))
        if FileManager.default.fileExists(atPath: dst.path) {
            try FileManager.default.removeItem(at: dst)
        }
        try FileManager.default.copyItem(at: url, to: dst)
        return dst
    }

    static func moveToImported(_ staged: URL, name: String) throws {
        let dst = importedDir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dst.path) {
            try FileManager.default.removeItem(at: dst)
        }
        try FileManager.default.moveItem(at: staged, to: dst)
    }

    static func listImported() -> [URL] {
        list(in: importedDir)
    }

    static func listSigned() -> [URL] {
        list(in: signedDir).filter { $0.pathExtension.lowercased() == "ipa" }
    }

    private static func list(in dir: URL) -> [URL] {
        let fm = FileManager.default
        guard let all = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { return [] }
        return all
            .filter { !$0.hasDirectoryPath }
            .sorted { date($0) > date($1) }
    }

    static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    static func size(ofPath path: String) -> Int {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let n = attrs[.size] as? Int else { return 0 }
        return n
    }

    static func date(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    static func dateText(of url: URL) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: date(url))
    }

    static func human(_ bytes: Int) -> String {
        if bytes <= 0 { return "—" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1024)
    }
}

