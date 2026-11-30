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
    static let card        = dyn(0xFFFFFF, 0x14161C)
    static let cardLight   = dyn(0xF2F4F7, 0x1D2028)
    static let stroke      = dyn(0xD7DEEB, 0x2C3038, alpha: 0.9)
    static let textPrimary = dyn(0x101A2C, 0xEDF1F7)
    static let textSecond  = dyn(0x4C5A75, 0x9AA5B5)
    static let textMuted   = dyn(0x8894A8, 0x66707E)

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
}

extension View {
    /// 卡片背景
    func brandCard(radius: CGFloat = 18, padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Brand.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(Brand.stroke, lineWidth: 1)
                    )
            )
    }
}
