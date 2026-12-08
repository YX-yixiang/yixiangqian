//
//  CertView.swift
//  艺祥签
//
//  本地证书：p12 + mobileprovision 都存在本机沙盒，签名在设备内完成
//

import SwiftUI

struct CertView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var certs = LocalCertStore.shared

    @State private var showImport = false
    @State private var deleting: LocalCert?
    @State private var pulling = false

    var body: some View {
        AppNavigation {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    explainCard

                    HStack {
                        Text("本机证书 \(certs.items.count) 张")
                            .font(.system(size: 12.5)).foregroundColor(Brand.textMuted)
                        Spacer()
                        Button { pullCerts() } label: {
                            HStack(spacing: 5) {
                                if pulling {
                                    ProgressView().scaleEffect(0.6).frame(width: 12, height: 12)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11, weight: .semibold))
                                }
                                Text(pulling ? "拉取中…" : "刷新拉取")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundColor(pulling ? Brand.textMuted : Brand.cyan)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.stroke, lineWidth: 1)))
                        }
                        .buttonStyle(.plain)
                        .disabled(pulling)

                        Button { showImport = true } label: {
                            Text("导入证书")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(Brand.textPrimary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Brand.cardLight).overlay(Capsule().stroke(Brand.stroke, lineWidth: 1)))
                        }
                        .buttonStyle(.plain)
                    }

                    if certs.items.isEmpty {
                        EmptyStateView(icon: "checkmark.seal",
                                       title: "还没有本地证书",
                                       subtitle: "点「刷新拉取」按本机 UDID 自动拉取，或用「导入证书」手动选 .p12 + .mobileprovision")
                    } else {
                        ForEach(certs.items) { c in
                            certCard(c)
                        }
                    }

                    footer
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
            .background(Brand.bgGradient.ignoresSafeArea())
            .navigationTitle("证书")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }.foregroundColor(Brand.cyan)
                }
            }
            .sheet(isPresented: $showImport) {
                ImportCertSheet().environmentObject(state)
            }
        }
    }

    /// 刷新拉取：按本机 UDID 去服务器把各证书站里属于这台设备的证书全拉下来
    private func pullCerts() {
        guard !pulling else { return }
        if state.currentUdid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            state.showToast(.init(text: "先保存本机 UDID，才能按设备拉证书", isError: true))
            return
        }
        pulling = true
        Task {
            do {
                let list = try await APIClient.shared.pullCerts()
                InstallLog.shared.add("刷新拉取：服务端返回 \(list.count) 本")
                var added = 0
                var existed = 0
                var failed = 0
                for c in list {
                    let before = LocalCertStore.shared.items.count
                    let appId = LocalCertStore.provisionAppId(base64: c.mobileprovision)
                    InstallLog.shared.add("拉到：\(c.name) · 证书站ID \(c.sourceId) · 到期 \(c.expireAt) · AppID=\(appId.isEmpty ? "未知" : appId)")
                    do {
                        _ = try LocalCertStore.shared.importPulled(c)
                        if LocalCertStore.shared.items.count > before { added += 1 } else { existed += 1 }
                    } catch {
                        failed += 1
                        InstallLog.shared.add("入库失败：\(c.name) · \(error.localizedDescription)")
                    }
                }
                InstallLog.shared.add("刷新拉取结果：新增 \(added) · 已存在/合并 \(existed) · 失败 \(failed) · 本机共 \(LocalCertStore.shared.items.count) 本")
                pulling = false
                if added == 0 && existed == 0 {
                    state.showToast(.init(text: failed > 0 ? "拉取到的证书解析失败，检查密码是否正确" : "没有拉取到证书", isError: true))
                } else if added == 0 {
                    state.showToast(.init(text: "拉到的 \(existed) 本本机已经有了", isError: false))
                } else {
                    var msg = "拉取到 \(added) 本证书"
                    if existed > 0 { msg += "，\(existed) 本已存在" }
                    if failed > 0 { msg += "，\(failed) 本解析失败" }
                    state.showToast(.init(text: msg, isError: false))
                }
            } catch {
                pulling = false
                InstallLog.shared.add("刷新拉取失败：\(error.localizedDescription)")
                state.showToast(.init(text: "拉取失败：\(error.localizedDescription)", isError: true))
            }
        }
    }

    private var explainCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill").foregroundColor(Brand.gold)
                Text("证书只存在这台设备里")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Brand.textPrimary)
            }
            Text("签名由编进 App 的 zsign 在本机完成，p12 私钥与描述文件不上传任何服务器。企业证书可分发到多台设备；个人/免费证书需要把本机 UDID 加进描述文件。")
                .font(.system(size: 12))
                .foregroundColor(Brand.textMuted)
                .lineSpacing(3)
        }
        .brandCard()
    }

    private func certCard(_ c: LocalCert) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Brand.blue.opacity(0.18))
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 19))
                        .foregroundColor(Brand.cyan)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 5) {
                    Text(c.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.textPrimary)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        TagView(text: c.hasProfile ? "可签名" : "缺描述文件",
                                color: c.hasProfile ? Brand.green : Brand.orange)
                        TagView(text: c.teamId.isEmpty ? "无 TeamID" : c.teamId, color: Brand.cyan)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    deleting = c
                } label: {
                    Image(systemName: "trash").foregroundColor(Brand.red).frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 9) {
                InfoRow(label: "描述文件 Bundle ID", value: c.bundleId.isEmpty ? "—" : c.bundleId, mono: true)
                InfoRow(label: "到期时间", value: c.expireAt.isEmpty ? "—" : c.expireAt)
                InfoRow(label: "设备白名单", value: c.deviceCount == 0 ? "不限设备（企业证书）" : "\(c.deviceCount) 台")
            }

            if c.deviceCount > 0 {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle").foregroundColor(Brand.orange)
                    Text("这是个人/免费证书：安装前确认本机 UDID 已加进该描述文件，否则会安装失败。")
                        .font(.system(size: 11))
                        .foregroundColor(Brand.textMuted)
                        .lineSpacing(2)
                }
            }
        }
        .brandCard()
        .alert("删除这张证书？", isPresented: .constant(deleting?.id == c.id)) {
            Button("删除", role: .destructive) {
                LocalCertStore.shared.remove(c)
                deleting = nil
            }
            Button("取消", role: .cancel) { deleting = nil }
        } message: {
            Text("p12 与描述文件会一起从本机删掉。")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("签名失败常见原因")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Brand.textSecond)
            Text("1. p12 密码填错或证书已过期；2. 描述文件里没有本机 UDID（个人证书）；3. 描述文件的 Bundle ID 与要签的应用不一致——在签名页填一个新的 Bundle ID 可以绕开；4. 应用自带不兼容的扩展或插件。")
                .font(.system(size: 11))
                .foregroundColor(Brand.textMuted)
                .lineSpacing(3)
        }
        .padding(.top, 6)
    }
}

