//
//  FilePicker.swift
//  艺祥签
//
//  统一用 UIKit 的文档选择器打开系统「文件」：
//  SwiftUI 的 fileImporter 在「弹窗里再弹窗」时经常静默失败（点了没反应），
//  这里直接找到最顶层的 ViewController 来 present，稳定得多。
//

import UIKit
import UniformTypeIdentifiers

final class FilePickerCoordinator: NSObject, UIDocumentPickerDelegate {
    /// 选择器关闭前需要保活
    private static var alive: FilePickerCoordinator?

    private var completion: ((URL?) -> Void)?
    private var multiCompletion: (([URL]) -> Void)?

    /// 一次选多个文件（证书导入用：p12 和描述文件一起选，或整包一起选）
    static func presentMultiple(_ types: [UTType] = [.item], onPick: @escaping ([URL]) -> Void) {
        let coordinator = FilePickerCoordinator()
        coordinator.multiCompletion = onPick
        alive = coordinator

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = coordinator
        picker.allowsMultipleSelection = true
        picker.modalPresentationStyle = .formSheet

        DispatchQueue.main.async {
            guard let top = coordinator.topViewController() else {
                onPick([])
                alive = nil
                return
            }
            top.present(picker, animated: true)
        }
    }

    static func present(_ types: [UTType] = [.item], onPick: @escaping (URL?) -> Void) {
        let coordinator = FilePickerCoordinator()
        coordinator.completion = onPick
        alive = coordinator

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = coordinator
        picker.allowsMultipleSelection = false
        picker.modalPresentationStyle = .formSheet

        DispatchQueue.main.async {
            guard let top = coordinator.topViewController() else {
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

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let m = multiCompletion { m(urls) } else { completion?(urls.first) }
        finish()
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        if let m = multiCompletion { m([]) } else { completion?(nil) }
        finish()
    }

    private func finish() {
        completion = nil
        multiCompletion = nil
        FilePickerCoordinator.alive = nil
    }
}
