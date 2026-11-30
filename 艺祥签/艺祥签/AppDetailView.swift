//
//  AppDetailView.swift
//  艺祥签
//

import SwiftUI

struct AppDetailView: View {
    let app: AppItem
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var certId: Int?
    @State private var isWorking = false
    @State private var result: TaskItem?
    @State private var errorText: String?

    private var validCerts: [CertItem] {
        state.certs.filter { $0.isValid }
    }

    private var selectedCert: CertItem? {
        if let certId, let c = validCerts.first(where: { $0.id == certId }) { return c }
        return validCerts.first
    }

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    head
                    infoCard
                    if let desc = app.description, !desc.isEmpty {
                        SectionCard(title: "应用介绍") {
                            Text(desc)
                                .font(.system(size: 13))
                                .foregroundColor(Brand.textSecond)
                                .lineSpacing(4)
                        }
                    }
                    certCard
                    actionArea
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
                .padding(.top, 8)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("应用详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
        }
        .yxqDetents(large: true)
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 14) {
            AppIconBadge(urlString: app.icon, size: 74)
            VStack(alignment: .leading, spacing: 6) {
                Text(app.name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Brand.textPrimary)
                Text(app.bundleId ?? "")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(Brand.textMuted)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    TagView(text: "v\(app.version ?? "1.0")", color: Brand.cyan)
                    TagView(text: app.sizeText ?? "—", color: Brand.textSecond)
                    if let c = selectedCert {
                        TagView(text: c.typeName ?? "证书", color: Brand.gold)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var infoCard: some View {
        SectionCard {
            VStack(spacing: 10) {
                InfoRow(label: "应用名称", value: app.name)
                InfoRow(label: "Bundle ID", value: app.bundleId ?? "—", mono: true)
                InfoRow(label: "版本", value: app.version ?? "—")
                InfoRow(label: "包大小", value: app.sizeText ?? "—")
                InfoRow(label: "分类", value: app.category ?? "应用")
                InfoRow(label: "签名方式", value: "服务端证书签名（zsign）")
            }
        }
    }

    private var certCard: some View {
        SectionCard(title: "选择签名证书", trailing: AnyView(
            Text("\(validCerts.count) 张可用")
                .font(.system(size: 11))
                .foregroundColor(Brand.textMuted)
        )) {
            if validCerts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("暂无可用证书")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Brand.orange)
                    Text("请先在「文件 → 导入的证书」里确认本机证书；如果没有，需要管理员在宝塔后台导入 .p12。")
                        .font(.system(size: 12))
                        .foregroundColor(Brand.textMuted)
                }
            } else {
                Menu {
                    ForEach(validCerts) { c in
                        Button {
                            certId = c.id
                        } label: {
                            Text("\(c.name)（\(c.typeName ?? "证书")）")
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(Brand.cyan)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedCert?.name ?? "选择证书")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Brand.textPrimary)
                            Text("到期 \(shortDate(selectedCert?.expireAt))")
                                .font(.system(size: 11))
                                .foregroundColor(Brand.textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").foregroundColor(Brand.textMuted)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Brand.cardLight)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Brand.stroke, lineWidth: 1)
                            )
                    )
                }
            }
        }
    }

    private var actionArea: some View {
        VStack(spacing: 12) {
            if isWorking {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(state.currentTask?.message ?? "正在提交签名任务…")
                            .font(.system(size: 13))
                            .foregroundColor(Brand.textSecond)
                        Spacer()
                        Text("\(state.currentTask?.progress ?? 0)%")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Brand.cyan)
                    }
                    ProgressView(value: Double(state.currentTask?.progress ?? 5), total: 100)
                        .tint(Brand.cyan)
                    Text("请保持应用在前台，签名完成后会自动出现安装按钮")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                }
                .brandCard(padding: 14)
            }

            if let result, result.status == "success" {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green)
                        Text("签名完成，可以安装了")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Brand.textPrimary)
                        Spacer()
                    }
                    PrimaryButton(title: "立即安装", systemImage: "arrow.down.app.fill") {
                        if let url = result.installUrl {
                            InstallHelper.install(url, fallback: result.plistUrl)
                        }
                    }
                    GhostButton(title: "复制安装链接", systemImage: "doc.on.doc") {
                        if let url = result.plistUrl {
                            InstallHelper.copy(url)
                            state.showToast(.init(text: "安装链接已复制", isError: false))
                        }
                    }
                    Text("安装期间请不要退出当前页面，回到桌面后可以看到进度圈。若提示「未受信任的开发者」，需在设置-通用-VPN与设备管理中信任对应证书。")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(3)
                }
                .brandCard(padding: 16)
            }

            if let errorText {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Brand.red)
                    Text(errorText)
                        .font(.system(size: 12.5))
                        .foregroundColor(Color(hex: 0xFFB3B3))
                        .lineSpacing(3)
                }
                .brandCard(padding: 14)
            }

            if result == nil {
                PrimaryButton(title: isWorking ? "签名中…" : "签名并安装",
                              systemImage: "signature",
                              enabled: !validCerts.isEmpty && !isWorking,
                              loading: isWorking) {
                    start()
                }
                Text("使用「\(selectedCert?.name ?? "证书")」重新签名后分发；签名次数将从账号额度中扣除。")
                    .font(.system(size: 11))
                    .foregroundColor(Brand.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func start() {
        guard state.isRegistered else {
            state.requestAuth(reason: "签名前必须先注册账号并获取 UDID")
            return
        }
        guard !state.currentUdid.isEmpty else {
            state.showToast(.init(text: "请先在「我的」获取本机 UDID 后再签名", isError: true))
            return
        }
        guard let cert = selectedCert else { return }
        errorText = nil
        result = nil
        isWorking = true
        state.currentTask = nil
        Task {
            do {
                let created = try await state.createTask(appId: app.id, certId: cert.id)
                let task = try await state.poll(taskId: created.taskId)
                if task.status == "success" {
                    result = task
                } else {
                    errorText = task.message ?? "签名失败，请更换证书或查看后台日志"
                }
                await state.refreshMe()
                await state.refreshTasks()
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }
}

