//
//  APIClient.swift
//  艺祥签
//
//  与「艺祥签」服务端通信（/api/v1）
//

import Foundation
import UIKit

enum AppEnv {
    /// 固定入口域名；App 内不可修改。服务端后台可通过 /api/v1/config 的 api_base 下发新地址。
    static let defaultAPIBase = "https://sign.yixsc.cn"

    private static let remoteBaseKey = "yxq.remoteBase"

    static var apiBaseURL: URL {
        let remote = UserDefaults.standard.string(forKey: remoteBaseKey) ?? ""
        let raw = remote.isEmpty ? defaultAPIBase : remote
        return URL(string: raw) ?? URL(string: defaultAPIBase)!
    }

    /// 应用服务端下发的 API 地址；返回是否发生变化
    @discardableResult
    static func applyServerBase(_ raw: String) -> Bool {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        guard !value.isEmpty,
              value.hasPrefix("https://") || value.hasPrefix("http://"),
              URL(string: value) != nil else { return false }
        let old = UserDefaults.standard.string(forKey: remoteBaseKey) ?? defaultAPIBase
        guard old != value else { return false }
        UserDefaults.standard.set(value, forKey: remoteBaseKey)
        return true
    }

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}

enum APIError: LocalizedError {
    case server(String)
    case unauthorized
    case network(String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .server(let m): return m
        case .unauthorized: return "登录已失效，请重新进入应用"
        case .network(let m): return "网络请求失败：\(m)"
        case .decoding: return "服务器返回格式异常"
        }
    }
}

struct EmptyPayload: Decodable {
    init() {}
    init(from decoder: Decoder) throws {}
}

struct P12PasswordResult: Decodable {
    let filename: String
    let size: Int
    let data: String
}

/// 上传进度代理
private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate {
    let progress: (Double) -> Void
    init(progress: @escaping (Double) -> Void) { self.progress = progress }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        let value = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        DispatchQueue.main.async { self.progress(min(0.99, value)) }
    }
}

final class APIClient {
    static let shared = APIClient()

    private(set) var token: String?
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    /// 网络状态回调：true=在线，false=离线（请求失败）
    var onConnectivity: ((Bool) -> Void)?

    /// 本地缓存目录：离线时直接用上次成功的结果，保证不依赖服务端也能打开
    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("yxqapi", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private init() {
        token = Keychain.read("yxq.token")
    }

    // MARK: - 离线缓存

    private func cacheKey(_ path: String, _ query: [String: String]? = nil) -> String {
        var key = path
        if let query, !query.isEmpty {
            let sorted = query.keys.sorted().map { "\($0)=\(query[$0] ?? "")" }
            key += "?" + sorted.joined(separator: "&")
        }
        return key
    }

    private func cacheURL(_ key: String) -> URL {
        let safe = key.data(using: .utf8)!.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
        return cacheDir.appendingPathComponent("\(safe).json")
    }

    private func saveCache(_ key: String, _ data: Data) {
        try? data.write(to: cacheURL(key), options: .atomic)
    }

    private func loadCache(_ key: String) -> Data? {
        try? Data(contentsOf: cacheURL(key))
    }

    private func mark(_ online: Bool) {
        DispatchQueue.main.async { self.onConnectivity?(online) }
    }

    /// 清空本地缓存（切换服务器地址时调用，避免串数据）
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDir)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func setToken(_ value: String?) {
        token = value
        if let value {
            Keychain.save("yxq.token", value)
        } else {
            Keychain.delete("yxq.token")
        }
    }

    // MARK: - 基础请求

    private func makeRequest(_ path: String, method: String, query: [String: String]?) throws -> URLRequest {
        guard var comps = URLComponents(url: AppEnv.apiBaseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw APIError.network("地址不合法")
        }
        if let query, !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { throw APIError.network("地址不合法") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func decode<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        do {
            let env = try decoder.decode(APIEnvelope<T>.self, from: data)
            if env.code == 401 {
                throw APIError.unauthorized
            }
            if env.code != 0 {
                throw APIError.server(env.msg.isEmpty ? "请求失败（\(env.code)）" : env.msg)
            }
            guard let payload = env.data else {
                throw APIError.server(env.msg)
            }
            return payload
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.decoding
        }
    }

    /// 一次把本机 UDID 在各证书站里的全部证书拉回来（有几本给几本）
    /// 走裸请求：证书是 base64 大包，不能进缓存
    func pullCerts() async throws -> [PulledCert] {
        let req = try makeRequest("/api/v1/cert/pull", method: "GET", query: nil)
        let (data, _) = try await URLSession.shared.data(for: req)
        let env = try decoder.decode(APIEnvelope<PulledCertList>.self, from: data)
        if env.code == 401 { throw APIError.unauthorized }
        if env.code != 0 {
            throw APIError.server(env.msg.isEmpty ? "拉取证书失败（\(env.code)）" : env.msg)
        }
        return env.data?.list ?? []
    }

    func get<T: Decodable>(_ path: String, query: [String: String]? = nil) async throws -> T {
        let key = cacheKey(path, query)
        let req = try makeRequest(path, method: "GET", query: query)
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let value: T = try decode(T.self, data: data)
            saveCache(key, data)
            mark(true)
            return value
        } catch let e as APIError {
            if case .unauthorized = e { throw e }
            if case .network = e, let cached = loadCache(key), let value = try? decode(T.self, data: cached) {
                mark(false)
                return value
            }
            if case .network = e { mark(false) }
            throw e
        } catch {
            if let cached = loadCache(key), let value = try? decode(T.self, data: cached) {
                mark(false)
                return value
            }
            mark(false)
            throw APIError.network(error.localizedDescription)
        }
    }

    func post<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        var req = try makeRequest(path, method: "POST", query: nil)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let value: T = try decode(T.self, data: data)
            if path.contains("/device/register") {
                // 设备注册结果做离线兜底，断网时也能进 App
                saveCache(cacheKey(path), data)
            }
            mark(true)
            return value
        } catch let e as APIError {
            if path.contains("/device/register"),
               let cached = loadCache(cacheKey(path)),
               let value = try? decode(T.self, data: cached) {
                mark(false)
                return value
            }
            if case .network = e { mark(false) }
            throw e
        } catch {
            if path.contains("/device/register"),
               let cached = loadCache(cacheKey(path)),
               let value = try? decode(T.self, data: cached) {
                mark(false)
                return value
            }
            mark(false)
            throw APIError.network(error.localizedDescription)
        }
    }

    // MARK: - 下载二进制（证书 zip 等）

    /// 下载原始文件，并把响应头一起返回（例如 X-Cert-P12-Password）
    func downloadData(_ path: String, query: [String: String]? = nil) async throws -> (Data, [AnyHashable: Any]) {
        let req = try makeRequest(path, method: "GET", query: query)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("服务器没有返回 HTTP 响应")
        }
        if http.statusCode == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            // 服务端错误通常是 JSON：{"code":1,"msg":"..."}
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = obj["msg"] as? String, !msg.isEmpty {
                throw APIError.server(msg)
            }
            throw APIError.server("下载失败（HTTP \(http.statusCode)）")
        }
        mark(true)
        return (data, http.allHeaderFields)
    }

    // MARK: - 修改 P12 密码

    func changeP12Password(fileURL: URL, oldPassword: String, newPassword: String) async throws -> URL {
        let fileData = try Data(contentsOf: fileURL)
        let boundary = "----YXQP12\(UUID().uuidString)"
        var body = Data()

        func append(_ text: String) {
            if let data = text.data(using: .utf8) {
                body.append(data)
            }
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"old_password\"\r\n\r\n")
        append(oldPassword)
        append("\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"new_password\"\r\n\r\n")
        append(newPassword)
        append("\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"p12\"; filename=\"\(fileURL.lastPathComponent)\"\r\n")
        append("Content-Type: application/x-pkcs12\r\n\r\n")
        body.append(fileData)
        append("\r\n--\(boundary)--\r\n")

        var req = try makeRequest("/api/v1/p12/password", method: "POST", query: nil)
        req.timeoutInterval = 120
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let (data, _) = try await URLSession.shared.data(for: req)
        let value: P12PasswordResult = try decode(P12PasswordResult.self, data: data)
        guard let bytes = Data(base64Encoded: value.data), !bytes.isEmpty else {
            throw APIError.server("服务器没有返回新的 p12 文件")
        }

        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("p12-new-\(UUID().uuidString).p12")
        try bytes.write(to: output, options: .atomic)
        return output
    }

    // MARK: - P12 签名 MobileConfig

    /// 用 p12（证书 + 私钥）给 .mobileconfig 描述文件做 PKCS#7 签名，返回签名后的本地文件。
    /// iOS 端没有 CMS 签名 API，这一步走服务端 openssl，临时文件签完即删。
    func signMobileConfig(configURL: URL, p12URL: URL, password: String) async throws -> URL {
        let configData = try Data(contentsOf: configURL)
        let p12Data = try Data(contentsOf: p12URL)
        let boundary = "----YXQMC\(UUID().uuidString)"
        var body = Data()

        func append(_ text: String) {
            if let data = text.data(using: .utf8) {
                body.append(data)
            }
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"password\"\r\n\r\n")
        append(password)
        append("\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"config\"; filename=\"\(configURL.lastPathComponent)\"\r\n")
        append("Content-Type: application/x-apple-aspen-config\r\n\r\n")
        body.append(configData)
        append("\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"p12\"; filename=\"\(p12URL.lastPathComponent)\"\r\n")
        append("Content-Type: application/x-pkcs12\r\n\r\n")
        body.append(p12Data)
        append("\r\n--\(boundary)--\r\n")

        var req = try makeRequest("/api/v1/p12/sign-mobileconfig", method: "POST", query: nil)
        req.timeoutInterval = 180
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let (data, _) = try await URLSession.shared.data(for: req)
        let value: MobileConfigSignResult = try decode(MobileConfigSignResult.self, data: data)
        guard let bytes = Data(base64Encoded: value.data), !bytes.isEmpty else {
            throw APIError.server("服务器没有返回签名后的描述文件")
        }
        let name = value.filename.isEmpty ? "profile-signed.mobileconfig" : value.filename
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: output)
        try bytes.write(to: output, options: .atomic)
        return output
    }

    // MARK: - 从已上传 IPA 提取插件

    func extractPlugins(uploadId: String) async throws -> PluginExtractResult {
        try await post("/api/v1/plugin/extract", body: ["upload_id": uploadId])
    }

    // MARK: - 上传 IPA（分块写入临时文件，避免占内存）

    func uploadIPA(fileURL: URL, progress: @escaping (Double) -> Void) async throws -> UploadResult {
        let boundary = "----YXQBoundary\(UUID().uuidString)"
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("yxq-upload-\(UUID().uuidString).ipa")

        FileManager.default.createFile(atPath: tmpURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: tmpURL)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let filename = fileURL.lastPathComponent
        var head = "--\(boundary)\r\n"
        head += "Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n"
        head += "Content-Type: application/octet-stream\r\n\r\n"
        if let headData = head.data(using: .utf8) {
            out.write(headData)
        }

        let input = try FileHandle(forReadingFrom: fileURL)
        while true {
            let chunk = try input.read(upToCount: 4 * 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            out.write(chunk)
        }
        try? input.close()
        if let tail = "\r\n--\(boundary)--\r\n".data(using: .utf8) {
            out.write(tail)
        }
        try out.close()

        var req = try makeRequest("/api/v1/sign/upload", method: "POST", query: nil)
        req.timeoutInterval = 900
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let delegate = UploadProgressDelegate(progress: progress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (data, _) = try await session.upload(for: req, fromFile: tmpURL)
            return try decode(UploadResult.self, data: data)
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }

    // MARK: - 本机签名包分片上传，换取 https 安装链接

    /// 本机 127.0.0.1 临时服务被系统安装器拒绝时（"无法连接 127.0.0.1"）的保底通路：
    /// 把签好的 IPA 按 2MB 分片传到服务器，服务器拼包后返回 https 的 itms-services 安装链接。
    func publishSignedIPA(fileURL: URL, name: String, bundleId: String, version: String,
                          progress: @escaping (Double) -> Void) async throws -> SignedPublish {
        let attr = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attr?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw APIError.server("安装包读不到，请重新签名") }

        let chunkSize = 2 * 1024 * 1024
        let total = max(1, Int((size + Int64(chunkSize) - 1) / Int64(chunkSize)))
        let uploadId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var done: SignedPublish?
        for index in 0..<total {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            let boundary = "----YXQPart\(UUID().uuidString)"
            var body = Data()
            func field(_ key: String, _ value: String) {
                let head = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n"
                body.append(Data(head.utf8))
            }
            field("upload_id", uploadId)
            field("index", String(index))
            field("total", String(total))
            field("name", name)
            field("bundle_id", bundleId)
            field("version", version)
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"part\(index)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
            body.append(chunk)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))

            var req = try makeRequest("/api/v1/sign/chunk", method: "POST", query: nil)
            req.timeoutInterval = 180
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            let (data, resp) = try await URLSession.shared.upload(for: req, from: body)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw APIError.server("服务器返回 \(http.statusCode)，安装包上传失败")
            }
            let ack: SignedChunkAck = try decode(SignedChunkAck.self, data: data)
            progress(Double(index + 1) / Double(total))
            if let url = ack.installUrl, !url.isEmpty {
                done = SignedPublish(taskId: ack.taskId ?? 0,
                                     installUrl: url,
                                     plistUrl: ack.plistUrl ?? "")
            }
        }
        guard let out = done else { throw APIError.server("服务器没有返回安装链接") }
        mark(true)
        return out
    }
}

/// 分片上传的通用应答：中间片只回 received/total，最后一片才带 install_url
struct SignedChunkAck: Decodable {
    let received: Int?
    let total: Int?
    let taskId: Int?
    let installUrl: String?
    let plistUrl: String?
}

struct SignedPublish {
    let taskId: Int
    let installUrl: String
    let plistUrl: String
}
