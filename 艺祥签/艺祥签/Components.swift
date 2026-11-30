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

// MARK: - App 图标

struct AppIconBadge: View {
    let urlString: String?
    var size: CGFloat = 54

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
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
            if let path = app.iconPath, let img = UIImage(contentsOfFile: path) {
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
            if let path, let img = UIImage(contentsOfFile: path) {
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

