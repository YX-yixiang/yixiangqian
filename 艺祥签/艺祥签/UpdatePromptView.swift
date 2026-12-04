//
//  UpdatePromptView.swift
//  艺祥签
//
//  启动时的版本更新弹窗：由服务端 /api/v1/version/check 驱动
//  样式对齐参考图：磨砂玻璃卡片 + 居中标题/版本/更新说明 + 「稍后」「前往下载」两个胶囊按钮
//

import SwiftUI
import UIKit

struct UpdatePromptView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var scheme
    let update: AppUpdate

    @State private var opening = false

    private var isLight: Bool { scheme == .light }
    private var titleColor: Color { isLight ? Color(white: 0.08) : Brand.textPrimary }
    private var subColor: Color { isLight ? Color(white: 0.42) : Brand.textSecond }
    private var bodyColor: Color { isLight ? Color(white: 0.18) : Brand.textPrimary.opacity(0.92) }

    var body: some View {
        ZStack {
            Color.black.opacity(isLight ? 0.28 : 0.5)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 0) {
                header
                noteBlock
                buttons
            }
            .frame(maxWidth: 316)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(isLight ? 0.55 : 0.12), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(isLight ? 0.16 : 0.5), radius: 28, x: 0, y: 12)
            )
            .padding(.horizontal, 28)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    // MARK: - 标题区（居中）

    private var header: some View {
        VStack(spacing: 8) {
            Text("发现新版本")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(titleColor)

            Text("最新版本：\(update.displayVersion)")
                .font(.system(size: 13.5))
                .foregroundColor(subColor)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 22)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    // MARK: - 更新说明（每条靠左）
    private var noteBlock: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(noteLines.enumerated()), id: \.offset) { _, line in
                    if isSectionTitle(line) {
                        Text(line)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(titleColor)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 3)
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(bodyColor.opacity(0.65))
                                .frame(width: 4, height: 4)
                                .padding(.top, 8)
                            Text(line)
                                .font(.system(size: 13))
                                .foregroundColor(bodyColor)
                                .multilineTextAlignment(.leading)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 300)
        .padding(.bottom, 18)
    }

    private func isSectionTitle(_ line: String) -> Bool {
        line.hasPrefix("【") && line.hasSuffix("】")
    }

    private var noteLines: [String] {
        let raw = (update.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return ["本次更新优化了使用体验与稳定性。"] }
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n")
            .map { line -> String in
                var text = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                for prefix in ["- ", "• ", "* "] where text.hasPrefix(prefix) {
                    text.removeFirst(prefix.count)
                }
                if let range = text.range(of: #"^\d+[.、]\s*"#, options: .regularExpression) {
                    text.removeSubrange(range)
                }
                return text
            }
            .filter { !$0.isEmpty }
        return lines.isEmpty ? ["本次更新优化了使用体验与稳定性。"] : lines
    }

    // MARK: - 两个按钮

    private var buttons: some View {
        HStack(spacing: 12) {
            glassButton(title: "稍后", filled: false) {
                dismiss()
            }
            glassButton(title: opening ? "正在打开…" : "前往下载", filled: true) {
                openInstall()
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
    }

    private func glassButton(title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(titleColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    Capsule()
                        .fill(buttonFill(filled))
                        .overlay(Capsule().stroke(buttonStroke, lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
    }

    private func buttonFill(_ filled: Bool) -> Color {
        if isLight {
            return filled ? Color.white.opacity(0.92) : Color.white.opacity(0.62)
        }
        return filled ? Color.white.opacity(0.2) : Color.white.opacity(0.1)
    }

    private var buttonStroke: Color {
        isLight ? Color.white.opacity(0.72) : Color.white.opacity(0.16)
    }

    private func dismiss() {
        // 稍后 = 关闭弹窗（本次启动不再打扰，下次启动仍会检查）
        state.appUpdate = nil
        state.postponeUpdate()
    }

    private func openInstall() {
        // 服务端放的是未签名包：直接拉 itms-services 清单，系统签名校验不过就静默丢弃，
        // 表现就是「点了更新、装完还是旧版本」。这里改成先下载 IPA，再用本机选中证书重签后递系统安装。
        guard let pkg = update.packageURL else {
            state.showToast(.init(text: "服务端未配置下载地址，请联系管理员", isError: true))
            return
        }
        let cert = LocalCertStore.shared.items.first { $0.id == state.selectedCertId }
            ?? LocalCertStore.shared.items.first
        guard let cert else {
            state.showToast(.init(text: "本机还没有可签名证书，先去证书页导入", isError: true))
            return
        }
        guard !opening else { return }
        opening = true
        Task {
            defer { DispatchQueue.main.async { opening = false } }
            do {
                let (tmp, _) = try await URLSession.shared.download(from: pkg)
                let ipa = FileManager.default.temporaryDirectory
                    .appendingPathComponent("update-\(update.build ?? "x").ipa")
                try? FileManager.default.removeItem(at: ipa)
                try FileManager.default.moveItem(at: tmp, to: ipa)
                state.showToast(.init(text: "新版本已下载，正在用证书签名…", isError: false))
                var opt = SignOptions()
                opt.bundleId = "com.yxqsign.app"
                opt.displayName = "艺祥签"
                let r = try await LocalSigner.shared.sign(ipa: ipa, cert: cert, options: opt)
                try? FileManager.default.removeItem(at: ipa)
                state.showToast(.init(text: "签名完成，交给系统安装，别退出 App", isError: false))
                DeviceInstaller.shared.install(ipa: r.ipa, bundleId: r.bundleId,
                                               version: r.version, title: r.name) { _ in }
            } catch {
                state.showToast(.init(text: "更新失败：\(error.localizedDescription)", isError: true))
            }
        }
    }
}
