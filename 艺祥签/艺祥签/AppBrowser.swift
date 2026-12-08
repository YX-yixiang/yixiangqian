//
//  AppBrowser.swift
//  艺祥签
//
//  解压后的应用浏览 + 应用图标独立目录。
//  下载 / 导入的 IPA 会先解包到 Documents/Extracted，这里让用户像芒果签那样
//  一层层进去看包内文件和图片；应用图标另存到 Documents/AppIcons 单独一个文件夹。
//

import SwiftUI
import UIKit

// MARK: - 应用图标库（单独文件夹）

enum AppIconLibrary {
    static var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AppIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 把抽出来的图标按「应用名.png」另存一份到图标文件夹，重名自动加序号
    @discardableResult
    static func save(name: String, fromPath src: String) -> String? {
        guard !src.isEmpty, FileManager.default.fileExists(atPath: src) else { return nil }
        let clean = String(name.map { "/\\:*?\"<>|".contains($0) ? Character("_") : $0 })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = clean.isEmpty ? "App" : String(clean.prefix(50))
        var dst = dir.appendingPathComponent(base + ".png")
        var n = 2
        while FileManager.default.fileExists(atPath: dst.path) {
            dst = dir.appendingPathComponent("\(base)-\(n).png")
            n += 1
            if n > 99 { break }
        }
        do {
            try FileManager.default.copyItem(atPath: src, toPath: dst.path)
            return dst.path
        } catch {
            return nil
        }
    }

    static func list() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return urls.filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { FileInbox.dateText(of: $0) > FileInbox.dateText(of: $1) }
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - 浏览目标

struct BrowseTarget: Identifiable {
    let url: URL
    let title: String
    var id: String { url.path }
}

// MARK: - 目录浏览

/// 作为 sheet 根视图时用这个（自带导航容器与关闭按钮）
struct FolderBrowserSheet: View {
    let target: BrowseTarget
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AppNavigation {
            Group {
                if FolderBrowserView.isDir(target.url) {
                    FolderBrowserView(root: target.url, title: target.title)
                } else {
                    FilePreviewView(url: target.url)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.accent)
                }
            }
        }
    }
}

struct FolderBrowserView: View {
    let root: URL
    let title: String

    @State private var items: [URL] = []
    @State private var loading = true

    var body: some View {
        VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                    Text(pathText)
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text("\(items.count) 项")
                        .font(.system(size: 10.5))
                        .foregroundColor(Brand.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                if loading {
                    Spacer()
                    ProgressView().tint(Brand.accent)
                    Spacer()
                } else if items.isEmpty {
                    Spacer()
                    EmptyStateView(icon: "folder", title: "这个目录是空的", subtitle: "包里没有可显示的内容")
                    Spacer()
                } else {
                    List {
                        ForEach(items, id: \.path) { u in
                            let isDir = Self.isDir(u)
                            NavigationLink {
                                if isDir {
                                    FolderBrowserView(root: u, title: u.lastPathComponent)
                                } else {
                                    FilePreviewView(url: u)
                                }
                            } label: {
                                row(u, isDir: isDir)
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .yxqHideScrollBackground()
                }
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        share(root)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .foregroundColor(Brand.accent)
                }
            }
            .task { await reload() }
    }

    private var pathText: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
        let p = root.path
        return p.hasPrefix(docs) ? String(p.dropFirst(docs.count)) : p
    }

    private func row(_ u: URL, isDir: Bool) -> some View {
        HStack(spacing: 10) {
            thumb(u, isDir: isDir)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(u.lastPathComponent)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(isDir ? "文件夹" : u.pathExtension.uppercased() + " 文件")
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isDir {
                Text(FileInbox.human(FileInbox.size(of: u)))
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.textSecond)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Brand.card)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        )
    }

    @ViewBuilder
    private func thumb(_ u: URL, isDir: Bool) -> some View {
        if isDir {
            Image(systemName: u.pathExtension.lowercased() == "app" ? "app.fill" : "folder.fill")
                .font(.system(size: 15))
                .foregroundColor(Brand.accent)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(Brand.accent.opacity(0.14)))
        } else if Self.isImage(u) {
            if let img = UIImage(contentsOfFile: u.path) {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                fileIcon(u)
            }
        } else {
            fileIcon(u)
        }
    }

    private func fileIcon(_ u: URL) -> some View {
        let ext = u.pathExtension.lowercased()
        let name: String
        let color: Color
        switch ext {
        case "plist": name = "list.bullet.rectangle"; color = Brand.orange
        case "png", "jpg", "jpeg", "car": name = "photo.fill"; color = Brand.green
        case "dylib", "framework", "a": name = "cpu"; color = Brand.accent
        case "mobileprovision": name = "checkmark.seal.fill"; color = Brand.green
        case "nib", "storyboardc": name = "rectangle.3.group"; color = Brand.accent
        case "strings", "json", "txt": name = "text.alignleft"; color = Brand.textSecond
        default: name = "doc.fill"; color = Brand.textSecond
        }
        return Image(systemName: name)
            .font(.system(size: 14))
            .foregroundColor(color)
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.14)))
    }

    private func reload() async {
        loading = true
        let u = root
        let list = await Task.detached(priority: .userInitiated) { () -> [URL] in
            let raw = (try? FileManager.default.contentsOfDirectory(
                at: u, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            return raw.sorted { a, b in
                let da = FolderBrowserView.isDir(a), db = FolderBrowserView.isDir(b)
                if da != db { return da }
                return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            }
        }.value
        items = list
        loading = false
    }

    static func isDir(_ u: URL) -> Bool {
        ((try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory) ?? false
    }

    static func isImage(_ u: URL) -> Bool {
        ["png", "jpg", "jpeg", "gif", "heic", "webp"].contains(u.pathExtension.lowercased())
    }

    private func share(_ u: URL) {
        let vc = UIActivityViewController(activityItems: [u], applicationActivities: nil)
        present(vc)
    }
}

// MARK: - 单文件预览

struct FilePreviewView: View {
    let url: URL

    @State private var text: String = ""
    @State private var loading = true

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if FolderBrowserView.isImage(url) {
                    if let img = UIImage(contentsOfFile: url.path) {
                        VStack(spacing: 8) {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Brand.cardLight)
                                )
                            Text("\(Int(img.size.width)) × \(Int(img.size.height)) 像素")
                                .font(.system(size: 11))
                                .foregroundColor(Brand.textMuted)
                        }
                        .brandCard()
                    } else {
                        infoCard("图片读不出来", "可能是 iOS 专用的压缩格式（如 Assets.car 里的图）")
                    }
                } else if loading {
                    HStack { Spacer(); ProgressView().tint(Brand.accent); Spacer() }
                        .padding(.vertical, 30)
                } else if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Brand.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .brandCard()
                } else {
                    infoCard("二进制文件", "这个类型不能直接预览，可以点右上分享导出到「文件」或电脑查看。")
                }

                VStack(alignment: .leading, spacing: 6) {
                    metaRow("名称", url.lastPathComponent)
                    metaRow("大小", FileInbox.human(FileInbox.size(of: url)))
                    metaRow("修改时间", FileInbox.dateText(of: url))
                    metaRow("位置", url.deletingLastPathComponent().lastPathComponent)
                }
                .brandCard()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .background(Brand.bgGradient.ignoresSafeArea())
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    if FolderBrowserView.isImage(url) {
                        Button {
                            if let img = UIImage(contentsOfFile: url.path) {
                                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                            }
                        } label: { Image(systemName: "square.and.arrow.down") }
                    }
                    Button {
                        present(UIActivityViewController(activityItems: [url], applicationActivities: nil))
                    } label: { Image(systemName: "square.and.arrow.up") }
                }
                .foregroundColor(Brand.accent)
            }
        }
        .task { await load() }
    }

    private func infoCard(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.textPrimary)
            Text(sub).font(.system(size: 11.5)).foregroundColor(Brand.textMuted).lineSpacing(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .brandCard()
    }

    private func metaRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(k).font(.system(size: 11.5)).foregroundColor(Brand.textMuted).frame(width: 62, alignment: .leading)
            Text(v).font(.system(size: 11.5)).foregroundColor(Brand.textSecond)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(3)
        }
    }

    private func load() async {
        if FolderBrowserView.isImage(url) { loading = false; return }
        let u = url
        let s = await Task.detached(priority: .userInitiated) { () -> String in
            let ext = u.pathExtension.lowercased()
            let size = FileInbox.size(of: u)
            if size > 2_000_000 { return "" }
            guard let d = try? Data(contentsOf: u) else { return "" }
            if ext == "plist" || d.starts(with: Data("bplist".utf8)) {
                if let any = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil),
                   let out = try? PropertyListSerialization.data(fromPropertyList: any, format: .xml, options: 0),
                   let s = String(data: out, encoding: .utf8) {
                    return s
                }
            }
            if let s = String(data: d, encoding: .utf8), !s.contains("\u{0}") {
                return String(s.prefix(60000))
            }
            return ""
        }.value
        text = s
        loading = false
    }
}

// MARK: - 通用弹窗呈现

func present(_ vc: UIViewController) {
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
          let win = scene.windows.first(where: { $0.isKeyWindow }),
          let root = win.rootViewController else { return }
    var top = root
    while let p = top.presentedViewController { top = p }
    top.present(vc, animated: true)
}