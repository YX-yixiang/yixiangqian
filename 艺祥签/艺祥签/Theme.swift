//
//  Theme.swift
//  艺祥签
//
//  统一配色与基础组件样式
//  外观模式（跟随系统 / 浅色 / 深色）由系统 trait 驱动，任何容器、弹窗、Toast 都自动跟随；
//  主题色（12 种）由 Palette 驱动，改动后全局立即重绘。
//

import SwiftUI
import UIKit

// MARK: - 主题色

enum AccentTheme: String, CaseIterable, Identifiable {
    case brand  = "default"
    case sakura = "sakura"
    case red    = "red"
    case orange = "orange"
    case yellow = "yellow"
    case green  = "green"
    case blue   = "blue"
    case purple = "purple"
    case pink   = "pink"
    case indigo = "indigo"
    case mint   = "mint"
    case cyan   = "cyan"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .brand:  return "默认"
        case .sakura: return "樱粉"
        case .red:    return "红色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .green:  return "绿色"
        case .blue:   return "蓝色"
        case .purple: return "紫色"
        case .pink:   return "粉色"
        case .indigo: return "靛蓝"
        case .mint:   return "薄荷"
        case .cyan:   return "青色"
        }
    }

    var color: Color {
        switch self {
        case .brand:  return Color(hex: 0x2F6BFF)
        case .sakura: return Color(hex: 0xFF9DB2)
        case .red:    return Color(hex: 0xFF4D4F)
        case .orange: return Color(hex: 0xFF9500)
        case .yellow: return Color(hex: 0xF5B400)
        case .green:  return Color(hex: 0x34C759)
        case .blue:   return Color(hex: 0x0A84FF)
        case .purple: return Color(hex: 0xAF52DE)
        case .pink:   return Color(hex: 0xFF2D55)
        case .indigo: return Color(hex: 0x5856D6)
        case .mint:   return Color(hex: 0x00C7BE)
        case .cyan:   return Color(hex: 0x32ADE6)
        }
    }

    static func from(_ raw: String) -> AccentTheme {
        AccentTheme(rawValue: raw) ?? .brand
    }
}

// MARK: - 全局调色板（只负责主题色）

final class Palette: ObservableObject {
    static let shared = Palette()

    /// 当前主题色 key，与 @AppStorage("yxq.accent") 同步
    @Published var accentKey = "default"

    var accent: AccentTheme { AccentTheme.from(accentKey) }

    func bootstrap() {
        accentKey = UserDefaults.standard.string(forKey: "yxq.accent") ?? "default"
    }

    func setAccent(_ key: String) {
        guard accentKey != key else { return }
        accentKey = key
    }
}

// MARK: - 颜色（浅色/深色都是动态色，随系统 trait 自动切换）

enum Brand {
    /// 动态色：同一颜色在浅色 / 深色下取不同值
    private static func dyn(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(UIColor { trait in
            UIColor(hex: trait.userInterfaceStyle == .dark ? dark : light, alpha: alpha)
        })
    }

    // 背景 / 卡片 / 文字
    static let background  = dyn(0xF7F8FB, 0x000000)
    static let background2 = dyn(0xEFF2F7, 0x080A0F)
    static let stroke      = dyn(0xD7DEEB, 0x2C3038, alpha: 0.9)
    static let textPrimary = dyn(0x101A2C, 0xEDF1F7)
    static let textSecond  = dyn(0x4C5A75, 0x9AA5B5)
    static let textMuted   = dyn(0x8894A8, 0x66707E)

    /// 卡片底色：毛玻璃模式下自动变半透明，所有用 Brand.card 的地方一起生效
    static var card: Color {
        glass ? dyn(0xFFFFFF, 0x1B1F27, alpha: 0.5) : dyn(0xFFFFFF, 0x14161C)
    }
    static var cardLight: Color {
        glass ? dyn(0xFFFFFF, 0x23272F, alpha: 0.4) : dyn(0xF2F4F7, 0x1D2028)
    }

    // 主题色：跟随「主题颜色」设置
    static var accent: Color { Palette.shared.accent.color }
    static var accentSoft: Color { Palette.shared.accent.color.lighter(0.42) }

    static var blue: Color { accent }
    static var cyan: Color { accent }

    // 功能色（不随主题变化，深色下略提亮）
    static let gold   = Color(hex: 0xF3C97A)
    static let green  = dyn(0x1FA97D, 0x3DDC97)
    static let red    = dyn(0xE5484D, 0xFF6B6B)
    static let orange = dyn(0xC98A16, 0xF6C445)

    static var gradient: LinearGradient {
        LinearGradient(colors: [accent, accentSoft], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static let goldGradient = LinearGradient(colors: [Color(hex: 0xF7DFA5), Color(hex: 0xD8A85A)], startPoint: .topLeading, endPoint: .bottomTrailing)

    static var bgGradient: LinearGradient {
        LinearGradient(colors: [background, background2], startPoint: .top, endPoint: .bottom)
    }

    /// 界面质感：standard 标准卡片 / glass 毛玻璃（主题设置里可切换）
    static var glass: Bool {
        UserDefaults.standard.string(forKey: "yxq.surface") == "glass"
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    /// 与白色混合，得到更亮的同色（用于渐变副色）
    func lighter(_ amount: Double) -> Color {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(
            .sRGB,
            red: Double(r) + (1 - Double(r)) * amount,
            green: Double(g) + (1 - Double(g)) * amount,
            blue: Double(b) + (1 - Double(b)) * amount,
            opacity: Double(a)
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// 支持 #RRGGBB / #AARRGGBB
    convenience init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt32(s, radix: 16) else { return nil }
        if s.count == 8 {
            self.init(hex: v & 0xFFFFFF, alpha: CGFloat((v >> 24) & 0xFF) / 255)
        } else {
            self.init(hex: v)
        }
    }
}

extension View {
    /// 卡片背景（跟随「界面质感」设置：标准白色 / 毛玻璃）
    func brandCard(radius: CGFloat = 18, padding: CGFloat = 16) -> some View {
        modifier(BrandCardModifier(radius: radius, padding: padding))
    }
}

/// 界面质感：由环境值驱动，切换后所有用 brandCard 的卡片会立刻重绘
private struct GlassEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var yxqGlass: Bool {
        get { self[GlassEnvironmentKey.self] }
        set { self[GlassEnvironmentKey.self] = newValue }
    }
}

struct BrandCardModifier: ViewModifier {
    var radius: CGFloat = 18
    var padding: CGFloat = 16
    @Environment(\.yxqGlass) private var glass

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background(
                Group {
                    if glass {
                        shape.fill(.ultraThinMaterial)
                    } else {
                        shape.fill(Brand.card)
                    }
                }
                .overlay(shape.stroke(Brand.stroke, lineWidth: 1))
            )
    }
}

// MARK: - 主题设置页（外观 / 配色 / 界面质感 / 启动画面）

// MARK: - 启动画面样式

enum LaunchStyle: String, CaseIterable, Identifiable {
    case brand   // 深底金印
    case cream   // 奶油白 + 手写 yx
    case accent  // 主题色渐变
    case system  // 跟随外观（浅底/深底）
    case custom  // 相册自定义

    var id: String { rawValue }

    var name: String {
        switch self {
        case .brand:  return "夜空"
        case .cream:  return "奶油"
        case .accent: return "主题色"
        case .system: return "跟随外观"
        case .custom: return "自定义"
        }
    }

    var desc: String {
        switch self {
        case .brand:  return "深底金字，默认品牌启动图"
        case .cream:  return "奶油白底 + 深紫手写 yx"
        case .accent: return "跟随当前主题颜色渐变"
        case .system: return "浅色下白底、深色下黑底"
        case .custom: return "从相册挑一张图铺满"
        }
    }
}

// MARK: - 自定义启动图存储

enum LaunchCoverStore {
    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("launch-cover.jpg")
    }

    static func image() -> UIImage? {
        UIImage(contentsOfFile: fileURL.path)
    }

    static func exists() -> Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    @discardableResult
    static func save(_ image: UIImage) -> Bool {
        let maxSide: CGFloat = 1200
        let w = image.size.width, h = image.size.height
        guard w > 0, h > 0 else { return false }
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: w * scale, height: h * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = scaled.jpegData(compressionQuality: 0.88) else { return false }
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - 底栏图标存储（自定义图片 / 图标包）

/// 一套底栏图标包（下载中心下发的都是 preset，本地导入的是 zip）
struct IconPack: Identifiable, Codable, Equatable {
    var slug: String
    var name: String
    var desc: String = ""
    /// preset = 按参数在本地渲染；zip = 用户导入的 PNG 包
    var kind: String = "preset"
    var color1: String = "#34C759"
    var color2: String = "#8BE28F"
    var shape: String = "squircle"   // squircle / circle / plain
    var outline: Bool = false
    /// 远程 zip 包的下载地址（kind == "zip" 时有效）
    var zip: String? = nil
    /// 远程预览图前缀，拼 -0.png ~ -4.png 使用
    var previewBase: String? = nil

    var id: String { slug }

    var remoteZipURL: URL? {
        guard let z = zip, !z.isEmpty else { return nil }
        return URL(string: z)
    }

    func previewURL(_ index: Int) -> URL? {
        guard let base = previewBase, !base.isEmpty else { return nil }
        return URL(string: base + "-\(index).png")
    }
}

enum IconPackStore {
    /// 内置的三套，随 App 走，不需要下载
    static let builtins: [IconPack] = [
        IconPack(slug: "builtin-cream", name: "奶油·纯色", desc: "奶油绿底 + 白色图标", kind: "preset",
                 color1: "#39C46E", color2: "#9BE7A8", shape: "squircle", outline: false),
        IconPack(slug: "builtin-enamel", name: "珐琅·纯色", desc: "宝蓝底 + 细白线图标", kind: "preset",
                 color1: "#2F6BFF", color2: "#7FB0FF", shape: "squircle", outline: true),
        IconPack(slug: "builtin-mono", name: "描边", desc: "透明底 + 跟随主题色", kind: "preset",
                 color1: "#00000000", color2: "#00000000", shape: "plain", outline: true)
    ]

    static var packsDir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("IconPacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 已下载 / 导入的包（存 UserDefaults）
    static func downloaded() -> [IconPack] {
        guard let data = UserDefaults.standard.data(forKey: "yxq.iconpacks"),
              let list = try? JSONDecoder().decode([IconPack].self, from: data) else { return [] }
        return list
    }

    static func saveDownloaded(_ list: [IconPack]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: "yxq.iconpacks")
        }
    }

    static func add(_ pack: IconPack) {
        var list = downloaded()
        if let idx = list.firstIndex(where: { $0.slug == pack.slug }) {
            list[idx] = pack
        } else {
            list.append(pack)
        }
        saveDownloaded(list)
    }

    static func remove(_ slug: String) {
        saveDownloaded(downloaded().filter { $0.slug != slug })
        try? FileManager.default.removeItem(at: packsDir.appendingPathComponent(slug))
    }

    static func all() -> [IconPack] {
        builtins + downloaded()
    }

    static func pack(_ slug: String) -> IconPack? {
        all().first { $0.slug == slug }
    }

    static var activeSlug: String {
        get { UserDefaults.standard.string(forKey: "yxq.tabbar.pack") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "yxq.tabbar.pack") }
    }

    /// zip 包里的第 index 张图标
    static func zipImage(slug: String, index: Int) -> UIImage? {
        UIImage(contentsOfFile: packsDir.appendingPathComponent("\(slug)/tab-\(index).png").path)
    }
}

/// 把 preset 参数渲染成 96×96 的图标（结果缓存，避免每次滚动重画）
enum IconPackRenderer {
    static let symbols: [(filled: String, outline: String)] = [
        ("tray.full.fill", "tray"),
        ("square.stack.3d.up.fill", "square.stack.3d.up"),
        ("folder.fill", "folder"),
        ("wrench.and.screwdriver.fill", "wrench.and.screwdriver"),
        ("person.crop.circle.fill", "person.crop.circle")
    ]

    private static var cache: [String: UIImage] = [:]

    static func image(pack: IconPack, index: Int, side: CGFloat = 96) -> UIImage? {
        guard index >= 0, index < symbols.count else { return nil }
        let key = "\(pack.slug)-\(index)-\(Int(side))-\(pack.outline)-\(Palette.shared.accentKey)"
        if let hit = cache[key] { return hit }
        let pair = symbols[index]
        let tint: UIColor
        let bg: (UIColor, UIColor)?
        switch pack.shape {
        case "plain":
            tint = UIColor(Brand.accent)
            bg = nil
        default:
            tint = .white
            bg = (UIColor(hexString: pack.color1) ?? .systemGreen,
                  UIColor(hexString: pack.color2) ?? .systemGreen)
        }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { ctx in
            if let bg {
                let rect = CGRect(x: 0, y: 0, width: side, height: side)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: pack.shape == "circle" ? side / 2 : side * 0.26)
                path.addClip()
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: [bg.0.cgColor, bg.1.cgColor] as CFArray,
                                             locations: [0, 1]) {
                    ctx.cgContext.drawLinearGradient(gradient,
                                                     start: CGPoint(x: 0, y: 0),
                                                     end: CGPoint(x: side, y: side),
                                                     options: [])
                }
            }
            let config = UIImage.SymbolConfiguration(pointSize: side * 0.46, weight: pack.outline ? .regular : .semibold)
            let name = pack.outline ? pair.outline : pair.filled
            guard let symbol = UIImage(systemName: name, withConfiguration: config)?
                .withTintColor(tint, renderingMode: .alwaysOriginal) else { return }
            let s = symbol.size
            symbol.draw(in: CGRect(x: (side - s.width) / 2, y: (side - s.height) / 2,
                                   width: s.width, height: s.height))
        }
        cache[key] = image
        return image
    }

    static func clearCache() { cache.removeAll() }
}

enum TabBarIconStore {
    static func fileURL(_ index: Int) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tabbar-\(index).png")
    }

    /// 底栏图标统一输出的点尺寸（原图是 96px，不缩放会被按 96pt 渲染得很大）
    /// 图标包多是带底色的贴纸，27pt 比系统图标略大一点，缩到 26 时细节会糊
    static let displaySide: CGFloat = 27

    /// 优先级：单张自定义图 > 当前图标包 > 系统图标
    static func image(_ index: Int) -> UIImage? {
        guard let raw = rawImage(index) else { return nil }
        return sized(raw, side: displaySide)
    }

    private static func rawImage(_ index: Int) -> UIImage? {
        if let custom = UIImage(contentsOfFile: fileURL(index).path) {
            return custom
        }
        let slug = IconPackStore.activeSlug
        guard !slug.isEmpty, let pack = IconPackStore.pack(slug) else { return nil }
        if pack.kind == "zip" {
            return IconPackStore.zipImage(slug: slug, index: index)
        }
        return IconPackRenderer.image(pack: pack, index: index)
    }

    private static func sized(_ image: UIImage, side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let out = renderer.image { _ in
            let w = image.size.width, h = image.size.height
            guard w > 0, h > 0 else { return }
            let scale = min(side / w, side / h)
            let size = CGSize(width: w * scale, height: h * scale)
            image.draw(in: CGRect(x: (side - size.width) / 2,
                                  y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        // 底栏（UITabBarItem）默认会把图标当模板图染成灰色，必须标记为原始渲染
        return out.withRenderingMode(.alwaysOriginal)
    }

    static func exists(_ index: Int) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(index).path)
    }

    @discardableResult
    static func save(_ image: UIImage, index: Int) -> Bool {
        let side: CGFloat = 96
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let scaled = renderer.image { _ in
            let w = image.size.width, h = image.size.height
            guard w > 0, h > 0 else { return }
            let scale = min(side / w, side / h)
            let size = CGSize(width: w * scale, height: h * scale)
            image.draw(in: CGRect(x: (side - size.width) / 2,
                                  y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        guard let data = scaled.pngData() else { return false }
        do {
            try data.write(to: fileURL(index), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func clear(_ index: Int) {
        try? FileManager.default.removeItem(at: fileURL(index))
    }

    static func clearAll() {
        for i in 0..<6 { clear(i) }
    }
}

// MARK: - 启动画面图形（预览与真实启动共用）

struct LaunchCoverView: View {
    var style: LaunchStyle
    var custom: UIImage?
    var compact = false

    var body: some View {
        ZStack {
            background
            VStack(spacing: compact ? 8 : 16) {
                emblem
                VStack(spacing: compact ? 2 : 6) {
                    Text("艺祥签")
                        .font(.system(size: compact ? 20 : 28, weight: .semibold, design: .rounded))
                        .foregroundColor(titleColor)
                    Text("本地签名 · 稳定分发")
                        .font(.system(size: compact ? 8 : 12, weight: .medium))
                        .foregroundColor(subtitleColor)
                }
            }
        }
    }

    private var emblemSize: CGFloat { compact ? 52 : 104 }

    private var emblem: some View {
        ZStack {
            RoundedRectangle(cornerRadius: emblemSize * 0.3, style: .continuous)
                .fill(emblemBg)
                .overlay(
                    RoundedRectangle(cornerRadius: emblemSize * 0.3, style: .continuous)
                        .stroke(emblemStroke, lineWidth: 1)
                )
            Text("yx")
                .font(.system(size: emblemSize * 0.42, weight: .semibold, design: .rounded))
                .foregroundColor(emblemFg)
        }
        .frame(width: emblemSize, height: emblemSize)
        .shadow(color: Color.black.opacity(style == .cream ? 0.12 : 0.35), radius: compact ? 6 : 18, y: compact ? 3 : 10)
    }

    private var isDarkBase: Bool {
        if style == .brand { return true }
        if style == .custom { return true }
        return false
    }

    private var titleColor: Color {
        switch style {
        case .brand:  return Color(hex: 0xF3C97A)
        case .cream:  return Color(hex: 0x433760)
        case .accent: return .white
        case .system: return Brand.textPrimary
        case .custom: return .white
        }
    }

    private var subtitleColor: Color {
        switch style {
        case .brand:  return Color(hex: 0xF3C97A).opacity(0.6)
        case .cream:  return Color(hex: 0x433760).opacity(0.55)
        case .accent: return Color.white.opacity(0.78)
        case .system: return Brand.textMuted
        case .custom: return Color.white.opacity(0.82)
        }
    }

    private var emblemBg: Color {
        switch style {
        case .brand:  return Color(hex: 0x141A24)
        case .cream:  return Color(hex: 0xFFFFFF)
        case .accent: return Color.white.opacity(0.18)
        case .system: return Brand.card
        case .custom: return Color.black.opacity(0.32)
        }
    }

    private var emblemFg: Color {
        switch style {
        case .brand:  return Color(hex: 0xF3C97A)
        case .cream:  return Color(hex: 0x433760)
        case .accent: return .white
        case .system: return Brand.accent
        case .custom: return .white
        }
    }

    private var emblemStroke: Color {
        style == .cream ? Color(hex: 0x433760).opacity(0.12) : Color.white.opacity(0.2)
    }

    @ViewBuilder
    private var background: some View {
        if style == .custom, let custom {
            Image(uiImage: custom)
                .resizable()
                .scaledToFill()
                .overlay(Color.black.opacity(0.28))
        } else if style == .accent {
            Brand.gradient
        } else {
            baseColor
        }
    }

    private var baseColor: Color {
        switch style {
        case .brand:  return Color(hex: 0x0B0E14)
        case .cream:  return Color(hex: 0xFCF9F6)
        case .system: return Brand.background
        default:      return Color(hex: 0x0B0E14)
        }
    }
}

// MARK: - 相册选图（iOS 15 也能用）

final class ImagePickerCoordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private static var alive: ImagePickerCoordinator?

    private var completion: ((UIImage?) -> Void)?

    static func present(source: UIImagePickerController.SourceType = .photoLibrary,
                        onPick: @escaping (UIImage?) -> Void) {
        guard UIImagePickerController.isSourceTypeAvailable(source) else {
            onPick(nil)
            return
        }
        let c = ImagePickerCoordinator()
        c.completion = onPick
        alive = c

        let picker = UIImagePickerController()
        picker.sourceType = source
        picker.delegate = c
        picker.allowsEditing = false

        DispatchQueue.main.async {
            guard let top = c.topViewController() else {
                onPick(nil)
                alive = nil
                return
            }
            top.present(picker, animated: true)
        }
    }

    private func topViewController() -> UIViewController? {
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

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = info[.originalImage] as? UIImage
        picker.dismiss(animated: true) {
            self.completion?(image)
            self.completion = nil
            ImagePickerCoordinator.alive = nil
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) {
            self.completion?(nil)
            self.completion = nil
            ImagePickerCoordinator.alive = nil
        }
    }
}

// MARK: - 主题设置页

struct ThemeSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var palette = Palette.shared

    @AppStorage("yxq.appearance") private var appearance = "system"
    @AppStorage("yxq.accent") private var accentKey = "default"
    @AppStorage("yxq.surface") private var surface = "standard"
    @AppStorage("yxq.launch") private var launch = "brand"
    @AppStorage("yxq.tabicon.style") private var tabIconStyle = "filled"
    @AppStorage("yxq.tabbar.version") private var tabBarVersion = 0

    @State private var tab = 0
    @State private var customCover: UIImage? = LaunchCoverStore.image()
    @State private var showCoverPreview = false
    @State private var showPackStore = false
    @State private var iconRefresh = 0

    private let tabs = ["外观", "配色", "启动画面", "底栏"]

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            VStack(spacing: 12) {
                topBar
                tabBar

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if tab == 0 {
                            appearanceBlock
                            surfaceBlock
                        } else if tab == 1 {
                            accentBlock
                        } else if tab == 2 {
                            launchBlock
                        } else {
                            tabBarBlock
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 44)
                }
                .id(iconRefresh)
            }
        }
        // 外观模式在本页也要立即生效，不等关闭弹窗
        .preferredColorScheme(appearance == "light" ? .light : (appearance == "dark" ? .dark : nil))
        .overlay {
            if showCoverPreview {
                LaunchCoverView(style: currentStyle, custom: customCover)
                    .ignoresSafeArea()
                    .onTapGesture { showCoverPreview = false }
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .onAppear { palette.setAccent(accentKey) }
        .sheet(isPresented: $showPackStore) {
            IconPackStoreView()
        }
    }

    private var currentStyle: LaunchStyle {
        LaunchStyle(rawValue: launch) ?? .brand
    }

    // MARK: 顶栏 / 分段

    private var topBar: some View {
        ZStack {
            Text("主题设置")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundColor(Brand.textPrimary)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Brand.card))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("完成")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { idx, name in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { tab = idx }
                } label: {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(tab == idx ? .white : Brand.textSecond)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            Capsule().fill(tab == idx ? Brand.accent : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Brand.cardLight)
        )
        .padding(.horizontal, 16)
    }

    // MARK: 外观

    private var appearanceBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            blockTitle("外观模式")

            HStack(spacing: 4) {
                ForEach([("system", "跟随系统"), ("light", "浅色"), ("dark", "深色")], id: \.0) { item in
                    let key = item.0
                    let name = item.1
                    Button {
                        appearance = key
                    } label: {
                        Text(name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(appearance == key ? Brand.textPrimary : Brand.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(appearance == key ? Brand.card : Color.clear)
                                    .shadow(color: Color.black.opacity(appearance == key ? 0.06 : 0), radius: 3, y: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cardLight)
            )

            tip("跟随系统时会随手机的浅色 / 深色设置自动切换，改完立刻生效。")
        }
    }

    // MARK: 界面质感

    private var surfaceBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            blockTitle("界面质感")

            VStack(spacing: 0) {
                surfaceRow(key: "standard", title: "标准卡片", desc: "白色卡片，清爽干净", icon: "square.fill")
                Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 54)
                surfaceRow(key: "glass", title: "毛玻璃", desc: "半透明卡片，背景透出渐变", icon: "circle.hexagongrid.fill")
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.card)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )

            tip("毛玻璃＝卡片半透明 + 背景虚化，作用到全 App 的卡片（主页、软件源、文件、工具、我的）。切换后点「完成」返回即可看到整体效果。")
        }
    }

    private func surfaceRow(key: String, title: String, desc: String, icon: String) -> some View {
        Button {
            surface = key
            bumpTabBar()          // 让主界面按新质感重建一次，立即生效
            iconRefresh += 1      // 本页卡片的预览也一起刷新
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Brand.accent.opacity(0.14))
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.accent)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(Brand.textPrimary)
                    Text(desc)
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                }

                Spacer()

                if surface == key {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Brand.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 配色

    private var accentBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                blockTitle("主题颜色")
                Spacer()
                Text("当前 \(AccentTheme.from(accentKey).name)")
                    .font(.system(size: 11.5))
                    .foregroundColor(Brand.textMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 16) {
                ForEach(AccentTheme.allCases) { theme in
                    Button {
                        accentKey = theme.rawValue
                        palette.setAccent(theme.rawValue)
                        // 透明底图标包跟随主题色，换色要重画
                        IconPackRenderer.clearCache()
                        bumpTabBar()
                        iconRefresh += 1
                    } label: {
                        VStack(spacing: 7) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(
                                        LinearGradient(colors: [theme.color, theme.color.lighter(0.45)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                                    )
                                if accentKey == theme.rawValue {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(.white)
                                }
                            }
                            .frame(height: 62)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(accentKey == theme.rawValue ? theme.color : Color.clear, lineWidth: 2.5)
                            )
                            .shadow(color: theme.color.opacity(0.32), radius: 8, y: 4)

                            Text(theme.name)
                                .font(.system(size: 11.5, weight: accentKey == theme.rawValue ? .semibold : .regular))
                                .foregroundColor(accentKey == theme.rawValue ? theme.color : Brand.textSecond)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            tip("主题颜色会影响按钮、高亮、进度条和渐变卡片，图标与文字颜色不变。")
        }
    }

    // MARK: 启动画面

    private var launchBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            blockTitle("启动画面")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(LaunchStyle.allCases) { style in
                        Button {
                            if style == .custom, !LaunchCoverStore.exists() {
                                pickPhoto()
                                return
                            }
                            launch = style.rawValue
                        } label: {
                            VStack(spacing: 8) {
                                LaunchCoverView(style: style,
                                                custom: style == .custom ? customCover : nil,
                                                compact: true)
                                    .frame(width: 96, height: 176)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(launch == style.rawValue ? Brand.accent : Brand.stroke,
                                                    lineWidth: launch == style.rawValue ? 2.5 : 1)
                                    )
                                    .overlay(alignment: .topTrailing) {
                                        if launch == style.rawValue {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 16))
                                                .foregroundColor(Brand.accent)
                                                .background(Circle().fill(Color.white))
                                                .offset(x: 6, y: -6)
                                        }
                                    }

                                Text(style.name)
                                    .font(.system(size: 11.5, weight: launch == style.rawValue ? .semibold : .regular))
                                    .foregroundColor(launch == style.rawValue ? Brand.accent : Brand.textSecond)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 2)
            }

            VStack(spacing: 0) {
                Button {
                    pickPhoto()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Brand.accent)
                        Text(LaunchCoverStore.exists() ? "更换自定义启动图" : "从相册选择启动图")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(Brand.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Brand.textMuted)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if LaunchCoverStore.exists() {
                    Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 14)
                    Button {
                        LaunchCoverStore.clear()
                        customCover = nil
                        if launch == LaunchStyle.custom.rawValue { launch = LaunchStyle.brand.rawValue }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "trash")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Brand.red)
                            Text("移除自定义图片")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundColor(Brand.red)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.card)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showCoverPreview = true }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("全屏预览")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.gradient))
            }
            .buttonStyle(.plain)

            tip("启动画面会在 App 冷启动时显示约 1 秒后淡出；改完下次打开生效，点「全屏预览」可先看效果。")
        }
    }

    // MARK: 底栏

    private let tabItems: [(name: String, filled: String, outline: String)] = [
        ("软件源", "tray.full.fill", "tray"),
        ("应用", "square.stack.3d.up.fill", "square.stack.3d.up"),
        ("文件", "folder.fill", "folder"),
        ("工具", "wrench.and.screwdriver.fill", "wrench.and.screwdriver"),
        ("我的", "person.crop.circle.fill", "person.crop.circle")
    ]

    private var tabBarBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            blockTitle("图标包")

            currentPackRow

            HStack(spacing: 10) {
                Button {
                    showPackStore = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2.fill").font(.system(size: 12, weight: .semibold))
                        Text("下载中心").font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.gradient))
                }
                .buttonStyle(.plain)

                Button {
                    importPack()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down").font(.system(size: 12, weight: .semibold))
                        Text("导入").font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundColor(Brand.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                    )
                }
                .buttonStyle(.plain)
            }

            blockTitle("图标风格")
                .padding(.top, 4)

            HStack(spacing: 4) {
                ForEach([("filled", "实心"), ("outline", "线框")], id: \.0) { item in
                    let key = item.0
                    let name = item.1
                    Button {
                        tabIconStyle = key
                        bumpTabBar()
                    } label: {
                        Text(name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(tabIconStyle == key ? Brand.textPrimary : Brand.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(tabIconStyle == key ? Brand.card : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cardLight)
            )

            blockTitle("自定义图标")
                .padding(.top, 2)

            VStack(spacing: 0) {
                ForEach(Array(tabItems.enumerated()), id: \.offset) { pair in
                    tabIconRow(index: pair.offset, item: pair.element)
                    if pair.offset < tabItems.count - 1 {
                        Rectangle().fill(Brand.stroke).frame(height: 1).padding(.leading, 60)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.card)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
            )

            Button {
                TabBarIconStore.clearAll()
                IconPackStore.activeSlug = ""
                bumpTabBar()
                iconRefresh += 1
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                    Text("全部恢复默认")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(Brand.textSecond)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Brand.cardLight)
                )
            }
            .buttonStyle(.plain)

            tip("图标包统一收在「下载中心」里挑，选好会先确认再替换底栏五个图标；「实心 / 线框」只影响系统图标。每一栏也可以单独从相册挑一张图（建议用透明背景的 PNG）。")
        }
    }

    /// 底栏页只显示当前在用的图标，具体有哪些包去「下载中心」看
    private var currentPackRow: some View {
        let slug = IconPackStore.activeSlug
        let pack: IconPack? = slug.isEmpty ? nil : IconPackStore.pack(slug)
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    if let pack {
                        packImage(pack, index: i)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    } else {
                        Image(systemName: tabIconStyle == "outline" ? tabItems[i].outline : tabItems[i].filled)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Brand.textSecond)
                            .frame(width: 20, height: 20)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.cardLight)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(pack?.name ?? "系统图标")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text(pack == nil ? "当前使用系统自带图标" : "当前使用的图标包")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }

            Spacer(minLength: 0)

            Button {
                showPackStore = true
            } label: {
                Text("更换")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Brand.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }


    private func packImage(_ pack: IconPack, index: Int) -> Image {
        if pack.kind == "zip",
           let ui = IconPackStore.zipImage(slug: pack.slug, index: index) {
            return Image(uiImage: ui)
        }
        if let ui = IconPackRenderer.image(pack: pack, index: index) {
            return Image(uiImage: ui)
        }
        return Image(systemName: "app.fill")
    }

    /// 导入 .zip：包里放 tab-0.png ~ tab-4.png（也可放在一个子文件夹里）
    private func importPack() {
        FilePickerCoordinator.present([.zip]) { url in
            guard let url else { return }
            Task { @MainActor in
                await installZipPack(from: url)
            }
        }
    }

    @MainActor
    private func installZipPack(from url: URL) async {
        let fm = FileManager.default
        let slug = "zip-\(Int(Date().timeIntervalSince1970))"
        let tmp = fm.temporaryDirectory.appendingPathComponent("pack-\(slug)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)

        let code = yxq_unzip(url.path, tmp.path)
        guard code == 0 else { return }

        // 在根目录或一层子目录里找 tab-0.png
        var source = tmp
        if !fm.fileExists(atPath: tmp.appendingPathComponent("tab-0.png").path),
           let subs = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            let dirs = subs.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            for d in dirs where fm.fileExists(atPath: d.appendingPathComponent("tab-0.png").path) {
                source = d
                break
            }
        }
        guard fm.fileExists(atPath: source.appendingPathComponent("tab-0.png").path) else {
            try? fm.removeItem(at: tmp)
            return
        }

        let dest = IconPackStore.packsDir.appendingPathComponent(slug, isDirectory: true)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        for i in 0..<5 {
            let from = source.appendingPathComponent("tab-\(i).png")
            let to = dest.appendingPathComponent("tab-\(i).png")
            if fm.fileExists(atPath: from.path) {
                try? fm.copyItem(at: from, to: to)
            }
        }
        try? fm.removeItem(at: tmp)

        let name = url.deletingPathExtension().lastPathComponent
        IconPackStore.add(IconPack(slug: slug, name: String(name.prefix(6)), desc: "本地导入", kind: "zip"))
        IconPackStore.activeSlug = slug
        bumpTabBar()
        iconRefresh += 1
    }

    private func tabIconRow(index: Int, item: (name: String, filled: String, outline: String)) -> some View {
        let custom = TabBarIconStore.image(index)
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Brand.accent.opacity(0.12))
                if let custom {
                    Image(uiImage: custom)
                        .renderingMode(.original)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: tabIconStyle == "outline" ? item.outline : item.filled)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.accent)
                }
            }
            .frame(width: 34, height: 34)

            Text(item.name)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundColor(Brand.textPrimary)

            Spacer()

            Button {
                pickTabIcon(index)
            } label: {
                Text(custom == nil ? "选图片" : "更换")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Brand.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Brand.accent.opacity(0.12)))
            }
            .buttonStyle(.plain)

            if custom != nil {
                Button {
                    TabBarIconStore.clear(index)
                    bumpTabBar()
                    iconRefresh += 1
                } label: {
                    Text("重置")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Brand.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func pickTabIcon(_ index: Int) {
        ImagePickerCoordinator.present { image in
            guard let image else { return }
            if TabBarIconStore.save(image, index: index) {
                bumpTabBar()
                iconRefresh += 1
            }
        }
    }

    /// 通知外界底栏需要重绘（RootView 监听同一个 key）
    private func bumpTabBar() {
        tabBarVersion += 1
    }

    private func pickPhoto() {
        ImagePickerCoordinator.present { image in
            guard let image else { return }
            if LaunchCoverStore.save(image) {
                customCover = LaunchCoverStore.image()
                launch = LaunchStyle.custom.rawValue
            }
        }
    }

    // MARK: 小组件

    private func blockTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundColor(Brand.textSecond)
    }

    private func tip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(Brand.textMuted)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
    }
}

// MARK: - 图标包下载中心

private struct RemotePack: Decodable {
    var slug: String?
    var name: String?
    var desc: String?
    var kind: String?
    var color1: String?
    var color2: String?
    var shape: String?
    var outline: Bool?
    var zip: String?
    var previewBase: String?
}

private struct RemotePackList: Decodable {
    var packs: [RemotePack]?
}

enum PackChoice: Identifiable {
    case system
    case pack(IconPack)

    var id: String {
        if case .pack(let p) = self { return p.slug }
        return "__system__"
    }
}

struct IconPackStoreView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("yxq.tabbar.pack") private var activeSlug = ""
    @AppStorage("yxq.tabbar.version") private var tabBarVersion = 0
    @AppStorage("yxq.tabicon.style") private var tabIconStyle = "filled"

    @State private var remote: [IconPack] = []
    @State private var loading = true
    @State private var failed = false
    @State private var refreshCount = 0
    @State private var choice: PackChoice?
    @State private var installing = ""
    @State private var notice = ""

    private let symbols: [(filled: String, outline: String)] = [
        ("tray.full.fill", "tray"),
        ("square.stack.3d.up.fill", "square.stack.3d.up"),
        ("folder.fill", "folder"),
        ("wrench.and.screwdriver.fill", "wrench.and.screwdriver"),
        ("person.crop.circle.fill", "person.crop.circle")
    ]

    private var allPacks: [IconPack] {
        var seen = Set<String>()
        var list: [IconPack] = []
        for p in IconPackStore.builtins + remote + IconPackStore.downloaded() {
            if seen.insert(p.slug).inserted { list.append(p) }
        }
        return list
    }

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            VStack(spacing: 10) {
                topBar

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        systemRow

                        if !notice.isEmpty {
                            HStack(spacing: 8) {
                                if !installing.isEmpty {
                                    ProgressView().tint(Brand.accent).scaleEffect(0.8)
                                }
                                Text(notice)
                                    .font(.system(size: 12))
                                    .foregroundColor(Brand.textSecond)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Brand.cardLight)
                            )
                        }

                        if loading {
                            HStack(spacing: 8) {
                                ProgressView().tint(Brand.accent)
                                Text("正在读取图标包…")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Brand.textMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 26)
                        } else if allPacks.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: failed ? "wifi.slash" : "square.grid.2x2")
                                    .font(.system(size: 28, weight: .semibold))
                                    .foregroundColor(Brand.textMuted)
                                Text(failed ? "加载失败，检查网络后点右上角刷新" : "还没有可用的图标包")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(Brand.textMuted)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                        } else {
                            ForEach(allPacks) { pack in
                                row(pack)
                            }
                        }

                        Text("点一下就成套替换底栏五个图标，会先弹窗确认。想单独换某一栏，用「底栏 → 自定义图标」。导入的 .zip 里需包含 tab-0.png ~ tab-4.png。")
                            .font(.system(size: 11))
                            .foregroundColor(Brand.textMuted)
                            .lineSpacing(3)
                            .padding(.top, 6)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 36)
                }
                .id(refreshCount)
            }
        }
        .task { await load() }
        .overlay { if choice != nil { confirmCard } }
    }

    /// 二次确认用自绘弹层：iOS 15 的 sheet 里系统 alert 经常弹不出来，点了像没反应
    private var confirmCard: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { choice = nil }

            VStack(spacing: 14) {
                Text("更换底栏图标")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text(alertMessage)
                    .font(.system(size: 13))
                    .foregroundColor(Brand.textSecond)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        choice = nil
                    } label: {
                        Text("取消")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Brand.textSecond)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Brand.cardLight)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmChoice()
                    } label: {
                        Text("更换")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Brand.accent)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Brand.card)
            )
            .padding(.horizontal, 40)
        }
        .zIndex(20)
    }

    private var alertMessage: String {
        guard let choice else { return "" }
        switch choice {
        case .system:
            return "底栏会恢复成系统自带的图标。"
        case .pack(let p):
            return "底栏五个图标会换成「\(p.name)」，随时可以再换回来。"
        }
    }

    private func confirmChoice() {
        guard let choice else { return }
        self.choice = nil
        switch choice {
        case .system:
            activeSlug = ""
            tabBarVersion += 1
        case .pack(let p):
            // 远程 zip 包还没落地时，先下载再换
            if p.kind == "zip", IconPackStore.zipImage(slug: p.slug, index: 0) == nil {
                Task { await installRemote(p) }
                return
            }
            let installed = IconPackStore.builtins.contains { $0.slug == p.slug }
                || IconPackStore.downloaded().contains { $0.slug == p.slug }
            if !installed { IconPackStore.add(p) }
            activeSlug = p.slug
            tabBarVersion += 1
        }
    }

    /// 远程 zip 包：下载 → 解压到 Documents/IconPacks/<slug>/ → 启用
    @MainActor
    private func installRemote(_ pack: IconPack) async {
        guard let url = pack.remoteZipURL else {
            notice = "「\(pack.name)」没有下载地址"
            return
        }
        installing = pack.slug
        notice = "正在下载「\(pack.name)」…"
        defer { installing = "" }

        let fm = FileManager.default
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 30
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: req)
            guard data.count > 1000 else { throw NSError(domain: "pack", code: -1) }

            let tmpZip = fm.temporaryDirectory.appendingPathComponent("\(pack.slug)-\(UUID().uuidString).zip")
            try data.write(to: tmpZip)

            let tmpDir = fm.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString)")
            try? fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let code = yxq_unzip(tmpZip.path, tmpDir.path)
            try? fm.removeItem(at: tmpZip)
            guard code == 0 else {
                try? fm.removeItem(at: tmpDir)
                notice = "解压失败，请重试"
                return
            }

            // 允许平铺，也允许放在一层子目录里
            var source = tmpDir
            if !fm.fileExists(atPath: tmpDir.appendingPathComponent("tab-0.png").path),
               let subs = try? fm.contentsOfDirectory(at: tmpDir,
                                                      includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles]) {
                for d in subs where fm.fileExists(atPath: d.appendingPathComponent("tab-0.png").path) {
                    source = d
                    break
                }
            }
            guard fm.fileExists(atPath: source.appendingPathComponent("tab-0.png").path) else {
                try? fm.removeItem(at: tmpDir)
                notice = "包里没有 tab-0.png"
                return
            }

            let dest = IconPackStore.packsDir.appendingPathComponent(pack.slug, isDirectory: true)
            try? fm.removeItem(at: dest)
            try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            for i in 0..<5 {
                let from = source.appendingPathComponent("tab-\(i).png")
                let to = dest.appendingPathComponent("tab-\(i).png")
                if fm.fileExists(atPath: from.path) {
                    try? fm.copyItem(at: from, to: to)
                }
            }
            try? fm.removeItem(at: tmpDir)

            IconPackStore.add(pack)
            activeSlug = pack.slug
            tabBarVersion += 1
            notice = "已换上「\(pack.name)」"
        } catch {
            notice = "下载失败：\(error.localizedDescription)"
        }
    }

    private var topBar: some View {
        ZStack {
            Text("图标包下载中心")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundColor(Brand.textPrimary)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Brand.card))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Brand.accent)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
    }

    private var systemRow: some View {
        let active = activeSlug.isEmpty
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: tabIconStyle == "outline" ? symbols[i].outline : symbols[i].filled)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.textSecond)
                        .frame(width: 22, height: 22)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.cardLight)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text("系统图标")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text("跟随「实心 / 线框」设置")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }

            Spacer()

            Button {
                if !active { choice = .system }
            } label: {
                Text(active ? "使用中" : "使用")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(active ? Brand.textMuted : .white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(active ? Brand.cardLight : Brand.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(active ? Brand.accent.opacity(0.55) : Brand.stroke, lineWidth: 1)
                )
        )
    }

    private func row(_ pack: IconPack) -> some View {
        let installed = IconPackStore.builtins.contains { $0.slug == pack.slug }
            || IconPackStore.downloaded().contains { $0.slug == pack.slug }
        let active = activeSlug == pack.slug
        return HStack(spacing: 12) {
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    preview(pack, index: i)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.cardLight)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(pack.name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
                Text(pack.desc.isEmpty ? "成套底栏图标" : pack.desc)
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                if !active && installing != pack.slug { choice = .pack(pack) }
            } label: {
                Group {
                    if installing == pack.slug {
                        HStack(spacing: 5) {
                            ProgressView().tint(.white).scaleEffect(0.65)
                            Text("下载中")
                        }
                    } else {
                        Text(active ? "使用中" : (installed ? "使用" : "下载"))
                    }
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(active ? Brand.textMuted : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(active ? Brand.cardLight : Brand.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(active ? Brand.accent.opacity(0.55) : Brand.stroke, lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private func preview(_ pack: IconPack, index: Int) -> some View {
        if pack.kind == "zip",
           let ui = IconPackStore.zipImage(slug: pack.slug, index: index) {
            Image(uiImage: ui).resizable().scaledToFit().frame(width: 22, height: 22)
        } else if pack.kind == "zip", let url = pack.previewURL(index) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Brand.cardLight)
                }
            }
            .frame(width: 22, height: 22)
        } else if let ui = IconPackRenderer.image(pack: pack, index: index) {
            Image(uiImage: ui).resizable().scaledToFit().frame(width: 22, height: 22)
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 16))
                .foregroundColor(Brand.textMuted)
                .frame(width: 22, height: 22)
        }
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        guard let url = URL(string: "https://sign.yixsc.cn/themes.json") else {
            failed = true
            return
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: request)
            let list = try JSONDecoder().decode(RemotePackList.self, from: data)
            remote = (list.packs ?? []).compactMap { p in
                guard let slug = p.slug, let name = p.name else { return nil }
                return IconPack(slug: slug,
                                name: name,
                                desc: p.desc ?? "",
                                kind: p.kind ?? "preset",
                                color1: p.color1 ?? "#34C759",
                                color2: p.color2 ?? "#8BE28F",
                                shape: p.shape ?? "squircle",
                                outline: p.outline ?? false,
                                zip: p.zip,
                                previewBase: p.previewBase)
            }
            refreshCount += 1
        } catch {
            failed = true
        }
    }
}
