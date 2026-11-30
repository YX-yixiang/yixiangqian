//
//  OnlineSignView.swift
//  艺祥签
//
//  工具页「在线签名」入口页：使用须知 + 跳转按钮（跳转地址由服务端下发，后台可改）
//

import SwiftUI
import UIKit

struct OnlineSignView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    private let rules: [String] = [
        "禁止使用本工具签名任何违法违规应用，包括但不限于：",
        "请确保您签名安装的应用来源合法合规。",
        "使用本工具即表示您同意承担相关责任。",
        "签名后的应用仅供个人测试使用，请勿传播。",
    ]

    private let subRules: [String] = [
        "侵权盗版应用",
        "钓鱼、欺诈类应用",
        "传播恶意软件的应用",
    ]

    var body: some View {
        ZStack {
            Brand.bgGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        noticeCard
                        recordsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 40)
                }
            }
        }
        .task {
            if state.config == nil { await state.loadConfig() }
            if state.tasks.isEmpty { await state.refreshTasks() }
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        ZStack {
            Text("在线签名")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Brand.textPrimary)

            HStack {
                Button {
                    dismiss()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Brand.card)
                            .overlay(Circle().stroke(Brand.stroke, lineWidth: 1))
                            .frame(width: 40, height: 40)
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Brand.textPrimary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    // MARK: - 使用须知

    private var noticeCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 42, weight: .semibold))
                .foregroundColor(Color(hex: 0xF7902E))
                .padding(.top, 8)

            Text("使用须知")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Brand.textPrimary)

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. " + rules[0])
                        .font(.system(size: 13.5))
                        .foregroundColor(Brand.textPrimary.opacity(0.9))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(subRules, id: \.self) { s in
                            Text("·  " + s)
                                .font(.system(size: 13))
                                .foregroundColor(Brand.textSecond)
                        }
                    }
                    .padding(.leading, 12)
                }

                ForEach(Array(rules.dropFirst().enumerated()), id: \.offset) { idx, s in
                    Text("\(idx + 2). " + s)
                        .font(.system(size: 13.5))
                        .foregroundColor(Brand.textPrimary.opacity(0.9))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                enterOnlineSign()
            } label: {
                HStack(spacing: 6) {
                    Text("同意并进入在线签名")
                        .font(.system(size: 15.5, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Brand.gradient)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Brand.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Brand.stroke, lineWidth: 1)
                )
        )
    }

    // MARK: - 签名记录

    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("签名记录")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.textPrimary)
                .padding(.top, 4)

            if serverTasks.isEmpty {
                VStack(spacing: 8) {
                    Text("暂无签名记录")
                        .font(.system(size: 13))
                        .foregroundColor(Brand.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 46)
            } else {
                VStack(spacing: 0) {
                    ForEach(serverTasks) { task in
                        recordRow(task)
                        if task.id != serverTasks.last?.id {
                            Rectangle().fill(Brand.stroke).frame(height: 1)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Brand.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Brand.stroke, lineWidth: 1)
                        )
                )
            }
        }
    }

    private var serverTasks: [TaskItem] {
        Array(state.tasks.prefix(8))
    }

    private func recordRow(_ task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "signature")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Brand.cyan)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Brand.cyan.opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(task.name ?? task.bundleId ?? "未命名应用")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(Brand.textPrimary)
                    .lineLimit(1)
                Text(task.createdAt ?? "")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
            }

            Spacer()

            Text(task.statusText)
                .font(.system(size: 11.5))
                .foregroundColor(statusColor(task))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func statusColor(_ task: TaskItem) -> Color {
        switch task.status {
        case "success": return Color(hex: 0x3DDC97)
        case "failed": return Color(hex: 0xE8574A)
        case "signing", "pending": return Brand.cyan
        default: return Brand.textMuted
        }
    }

    // MARK: - 跳转

    private func enterOnlineSign() {
        let raw = (state.config?.onlineSignUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else {
            state.showToast(.init(text: "服务端未配置在线签名地址，请在后台「系统设置」里填写", isError: true))
            return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
            if !ok {
                UIPasteboard.general.string = raw
                state.showToast(.init(text: "无法打开链接，已复制到剪贴板", isError: false))
            }
        }
    }
}
