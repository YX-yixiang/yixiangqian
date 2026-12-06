//
//  Components.swift
//  艺祥签
//

import SwiftUI
import UIKit

// MARK: - 兼容 iOS 15

/// iOS 16 用 NavigationStack，iOS 15 自动退回 NavigationView。
struct AppNavigation<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }
                .navigationViewStyle(.stack)
        }
    }
}

extension View {
    /// iOS 16 才有 presentationDetents，iOS 15 保持默认高度。
    @ViewBuilder
    func yxqDetents(medium: Bool = false, large: Bool = false, height: CGFloat? = nil) -> some View {
        if #available(iOS 16.0, *) {
            if let height {
                self.presentationDetents([.height(height)])
            } else if medium && large {
                self.presentationDetents([.medium, .large])
            } else if medium {
                self.presentationDetents([.medium])
            } else if large {
                self.presentationDetents([.large])
            } else {
                self
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func yxqHideScrollBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self
        }
    }

    @ViewBuilder
    func yxqHideNavigationBar() -> some View {
        if #available(iOS 16.0, *) {
            self.toolbar(.hidden, for: .navigationBar)
        } else {
            self.navigationBarHidden(true)
        }
    }
}

// MARK: - 品牌图标

struct BrandIcon: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Brand.gradient)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                .shadow(color: Brand.blue.opacity(0.45), radius: size * 0.22, x: 0, y: size * 0.12)
            Text("签")
                .font(.system(size: size * 0.52, weight: .semibold, design: .serif))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 标签

struct TagView: View {
    let text: String
    var color: Color = Brand.blue

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(color.opacity(0.35), lineWidth: 0.8))
    }
}

// MARK: - 主按钮

struct PrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var loading: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if loading {
                    ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(0.85)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(enabled ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.cardLight))
            )
            .foregroundColor(enabled ? .white : Brand.textMuted)
            .shadow(color: enabled ? Brand.blue.opacity(0.35) : .clear, radius: 12, x: 0, y: 8)
        }
        .disabled(!enabled || loading)
    }
}

struct GhostButton: View {
    let title: String
    var systemImage: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).font(.system(size: 14, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Brand.cardLight)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Brand.stroke, lineWidth: 1)
                    )
            )
            .foregroundColor(Brand.textPrimary)
        }
    }
}

// MARK: - App 图标缓存

/// 远程图标统一走这里：先内存、再本地磁盘缓存，只有第一次才真正下载。
/// 列表滚动、断网重进都不会再出现「图标一直转圈 / 加载不出来」。
final class IconCache {
    static let shared = IconCache()

    private let mem = NSCache<NSString, UIImage>()
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private func key(_ url: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in url.utf8 {
            h = (h ^ UInt64(b)) &* 1099511628211
        }
        return String(h, radix: 16)
    }

    func cached(_ url: String) -> UIImage? {
        if let m = mem.object(forKey: url as NSString) { return m }
        let p = dir.appendingPathComponent(key(url) + ".img")
        guard let d = try? Data(contentsOf: p), let img = UIImage(data: d) else { return nil }
        mem.setObject(img, forKey: url as NSString)
        return img
    }

    @discardableResult
    func store(_ url: String, _ data: Data) -> UIImage? {
        guard let img = UIImage(data: data) else { return nil }
        mem.setObject(img, forKey: url as NSString)
        try? data.write(to: dir.appendingPathComponent(key(url) + ".img"))
        return img
    }

    /// 图标地址规整：软件源里给的 icon 经常是相对路径（/icons/x.png、icons/x.png）、
    /// 带中文或空格、或者前后有空格换行，直接 URL(string:) 会得到 nil，图标就永远是占位图。
    /// 这里先按源地址补全，再做百分号转义。
    static func resolveURL(_ raw: String, base: String? = nil) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        var u = URL(string: s)
        if u == nil, let enc = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            u = URL(string: enc)
        }
        guard var url = u else { return nil }
        if url.scheme == nil {
            // 相对路径：拿源 JSON 的地址当基准
            guard let b = base?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let bu = URL(string: b) ?? URL(string: b.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""),
                  let joined = URL(string: s, relativeTo: bu)?.absoluteURL
            else { return nil }
            url = joined
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    /// 本地已有就直接返回，没有才下载；下载成功落盘，下次秒开
    func fetch(_ url: String, base: String? = nil) async -> UIImage? {
        if let c = cached(url) { return c }
        guard let u = IconCache.resolveURL(url, base: base) else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 15
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return store(url, data)
    }

    /// 把一张图落成本地 PNG，供「未签名队列」直接读文件
    func saveLocalPNG(_ image: UIImage, name: String = UUID().uuidString) -> String? {
        guard let data = image.pngData() else { return nil }
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pending/icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let dst = d.appendingPathComponent("\(name).png")
        guard (try? data.write(to: dst)) != nil else { return nil }
        return dst.path
    }
}

// MARK: - App 图标

/// 图标落盘时记的是绝对路径，里面带 App 数据容器的 UUID。
/// 自签 App 重新安装 / 换版本后容器 UUID 会变，旧路径全部失效，
/// 表现就是「已导入和已下载的 App 图标全读不出来」。
/// 这里按当前容器重新定位一次：先原路径，再拿 /Documents/ 之后的相对段拼到当前沙盒。
func yxqResolveLocalImagePath(_ path: String?) -> String? {
    guard let path, !path.isEmpty else { return nil }
    let fm = FileManager.default
    if fm.fileExists(atPath: path) { return path }
    let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    if let r = path.range(of: "/Documents/") {
        let rel = String(path[r.upperBound...])
        let p = docs.appendingPathComponent(rel).path
        if fm.fileExists(atPath: p) { return p }
    }
    let name = (path as NSString).lastPathComponent
    for sub in ["Pending/icons", "Icons", "Signed/icons"] {
        let p = docs.appendingPathComponent(sub).appendingPathComponent(name).path
        if fm.fileExists(atPath: p) { return p }
    }
    return nil
}

/// 读本地图片：路径失效时自动按当前容器重定位
func yxqLoadLocalImage(_ path: String?) -> UIImage? {
    guard let p = yxqResolveLocalImagePath(path) else { return nil }
    return UIImage(contentsOfFile: p)
}

struct AppIconBadge: View {
    let urlString: String?
    var size: CGFloat = 54
    var baseURL: String? = nil
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(Brand.stroke, lineWidth: 1)
        )
        .task(id: urlString) {
            guard let urlString, !urlString.isEmpty else { return }
            if let hit = IconCache.shared.cached(urlString) {
                image = hit
                return
            }
            image = await IconCache.shared.fetch(urlString, base: baseURL)
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x22314C), Color(hex: 0x16223A)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: size * 0.34))
                .foregroundColor(Brand.cyan.opacity(0.6))
        }
    }
}

/// 本地队列里的 App 图标：优先用从 IPA 抽出来的 PNG，其次远程 URL，最后占位图
struct PendingIconBadge: View {
    let app: PendingApp
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let img = yxqLoadLocalImage(app.iconPath) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else if !app.icon.isEmpty {
                AppIconBadge(urlString: app.icon, size: size)
            } else {
                AppIconBadge(urlString: nil, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(Brand.stroke, lineWidth: 1)
        )
    }
}

/// 已签名产物等本地图片路径图标
struct LocalImageBadge: View {
    let path: String?
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let img = yxqLoadLocalImage(path) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                AppIconBadge(urlString: nil, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .stroke(Brand.stroke, lineWidth: 1)
        )
    }
}

// MARK: - 空状态

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Brand.textMuted)
            Text(title).font(.system(size: 15, weight: .medium)).foregroundColor(Brand.textSecond)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

// MARK: - 区块卡片

struct SectionCard<Content: View>: View {
    var title: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .brandCard(padding: 16)
    }
}

// MARK: - 左滑删除

private struct SwipeDeleteModifier: ViewModifier {
    var action: () -> Void
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Brand.red.opacity(0.16))

            Button {
                withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
                action()
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .semibold))
                    Text("删除")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundColor(.white)
                .frame(width: 82)
                .frame(maxHeight: .infinity)
                .background(Brand.red)
            }
            .buttonStyle(.plain)

            content
                .offset(x: offset)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onChanged { value in
                    let dx = value.translation.width
                    guard abs(dx) > abs(value.translation.height), dx < 0 else { return }
                    offset = max(-92, dx)
                }
                .onEnded { value in
                    let dx = value.translation.width
                    if dx < -165 {
                        withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
                        action()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            offset = dx < -52 ? -82 : 0
                        }
                    }
                }
        )
    }
}

extension View {
    /// 在 ScrollView 的自定义卡片上实现左滑删除（不依赖 List）
    func swipeToDelete(_ action: @escaping () -> Void) -> some View {
        modifier(SwipeDeleteModifier(action: action))
    }
}

// MARK: - 提示气泡

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundColor(toast.isError ? Brand.red : Brand.green)
            Text(toast.text)
                .font(.system(size: 13))
                .foregroundColor(Brand.textPrimary)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(toast.isError ? Brand.red.opacity(0.4) : Brand.green.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        )
        .padding(.horizontal, 24)
    }
}

// MARK: - 提示浮层（盖在弹窗之上）

/// SwiftUI 的 .sheet / .fullScreenCover 是独立呈现层，挂在根视图上的 overlay 会被弹窗整个盖住，
/// 导致「报错提示要先把弹窗关掉才看得见」。这里把提示单独放进一个 alert 级别的 UIWindow，
/// 不管当前开着哪个弹窗，提示都浮在最上面；窗口不接收触摸，不影响下面的操作。
@MainActor
final class ToastWindow {
    static let shared = ToastWindow()
    private var window: UIWindow?

    func install(state: AppState) {
        if window != nil { relayout(); return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }

        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        w.backgroundColor = .clear
        w.isUserInteractionEnabled = false
        let host = UIHostingController(rootView: ToastWindowRoot().environmentObject(state))
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        w.rootViewController = host
        w.frame = scene.coordinateSpace.bounds
        w.isHidden = false
        window = w
    }

    func relayout() {
        guard let w = window, let scene = w.windowScene else { return }
        w.frame = scene.coordinateSpace.bounds
    }
}

private struct ToastWindowRoot: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let toast = state.toast {
                ToastView(toast: toast)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: state.toast?.id)
        .allowsHitTesting(false)
    }
}

// MARK: - 字段行

struct InfoRow: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(Brand.textSecond)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundColor(Brand.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 搜索框

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(Brand.textMuted)
            TextField("搜索应用或 Bundle ID", text: $text)
                .foregroundColor(Brand.textPrimary)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(Brand.textMuted)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Brand.cardLight)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }
}

