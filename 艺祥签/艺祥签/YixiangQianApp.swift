//
//  艺祥签App.swift
//  艺祥签
//

import SwiftUI
import UIKit

@main
struct YixiangQianApp: App {
    @StateObject private var state = AppState.shared

    init() {
        Palette.shared.bootstrap()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .task { await state.bootstrap() }
                .onOpenURL { url in
                    guard url.scheme == "yixiangqian", url.host == "udid",
                          let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
                    func q(_ n: String) -> String {
                        comps.queryItems?.first(where: { $0.name == n })?.value ?? ""
                    }
                    let udid = q("udid")
                    guard !udid.isEmpty else {
                        // 系统回传解析失败：给手动入口，别让用户卡在设置里
                        if q("failed") == "1" {
                            state.showToast(.init(text: "描述文件已装，但没读到 UDID，可重试一次", isError: true))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                UdidFetcher.shared.presentInstallHint()
                            }
                        }
                        return
                    }
                    let product = q("product")
                    let version = q("version")
                    let serial = q("serial")
                    let info = [product, version, serial].filter { !$0.isEmpty }.joined(separator: " · ")
                    UdidFetcher.shared.save(udid, info: info, product: product, serial: serial)
                    state.showToast(.init(text: "已读取本机 UDID", isError: false))
                }
                .onAppear { ToastWindow.shared.install(state: state) }
        }
    }

}

enum InstallHelper {
    /// 通过 itms-services 拉起系统安装
    static func install(_ installUrl: String, fallback plistUrl: String?, completion: ((Bool) -> Void)? = nil) {
        guard let url = URL(string: installUrl) else { completion?(false); return }
        InstallLog.shared.add("拉起安装：\(installUrl)")
        UIApplication.shared.open(url, options: [:]) { ok in
            InstallLog.shared.add("拉起安装返回：\(ok ? "已交给系统" : "失败")")
            if !ok, let plist = plistUrl {
                UIPasteboard.general.string = plist
                NotificationCenter.default.post(name: .yxqInstallFallback, object: nil)
            }
            completion?(ok)
        }
    }

    /// 依次尝试多个安装地址（本机回环 / 局域网），第一个能打开的就用
    static func install(_ installUrls: [String], fallback plistUrl: String?) {
        InstallLog.shared.add("待尝试安装地址：\(installUrls)")
        var rest = installUrls
        func next() {
            guard !rest.isEmpty else { return }
            let one = rest.removeFirst()
            install(one, fallback: plistUrl) { ok in
                if !ok { next() }
            }
        }
        next()
    }

    static func copy(_ text: String) {
        UIPasteboard.general.string = text
    }
}

extension Notification.Name {
    static let yxqInstallFallback = Notification.Name("yxqInstallFallback")
    static let yxqSignedChanged = Notification.Name("yxqSignedChanged")
}
