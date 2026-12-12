import Foundation
import SwiftUI
import os

/// **检查更新**
///
/// ## 为什么需要它
///
/// App Store 上架后，用户没法像 PC 软件那样在"关于"里看到"检查更新"按钮 ——
/// iOS 的更新由 App Store 统一接管。但很多用户不知道可以跳转到 App Store 页面，
/// 于是永远停留在旧版本。一个"检查更新"入口能显著提升版本渗透率。
///
/// ## ⚠️ 这是全 App 唯一的网络请求
///
/// 这一点必须在隐私政策里如实说明（见 `WebSite/privacy.html` 第 6 节）。
///
/// 本模块只做一件事：向 Apple 官方的 iTunes Lookup 接口发一次 GET，
/// 拿到 App Store 上该 App 的最新版本号与商店链接。
///
/// **发送的内容**：仅一个 Bundle ID 字符串 —— 这是 App 的公开标识符。
/// **不发送**：设备标识符、用户 ID、位置、目的地数据，或任何其他信息。
/// **接收方**：Apple Inc.（`itunes.apple.com`），开发者无法读取或留存任何内容。
/// **触发时机**：仅在用户主动点击「检查更新」时。**不在后台自动检查，不在启动时检查。**
///
/// ## 隐私友好的实现细节
///
/// - 不带任何自定义请求头（不带 UA 指纹、不带追踪参数）
/// - 不写 cookie、不存响应到磁盘
/// - 请求结果只在内存里用完即弃
/// - 失败时静默降级，不重试、不上报
enum UpdateChecker {

    /// 本 App 的 Bundle ID
    ///
    /// ⚠️ 与 `project.yml` 的 `PRODUCT_BUNDLE_IDENTIFIER` 保持一致。
    private static let bundleId = "com.vic.xiaochai.guard"

    /// Apple 官方 iTunes Lookup 接口
    ///
    /// 这是 Apple 的公开文档接口，不需要任何 API Key。
    private static let lookupURL =
        "https://itunes.apple.com/lookup?bundleId=\(bundleId)"

    private static let logger = Logger(subsystem: "com.vic.xiaochai.guard",
                                       category: "update")

    /// 检查结果
    enum Result {
        /// 已是最新
        case upToDate
        /// 有新版本
        ///
        /// ⚠️ `storeURL` 是可选的 —— 接口异常时可能拿不到商店链接，
        /// 但「有新版本」这个事实仍然要告诉用户。
        case updateAvailable(version: String, notes: String?, storeURL: URL?)
        /// 网络失败或接口异常
        case failed
        /// App 尚未上架到 App Store（接口返回 0 条）
        case notOnAppStore
    }

    /// 异步检查是否有新版本
    ///
    /// - Parameter currentVersion: 当前运行的版本号（如 "1.0"）
    /// - Returns: 检查结果
    static func check(currentVersion: String) async -> Result {
        guard let url = URL(string: lookupURL) else { return .failed }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        // ⚠️ **不加任何自定义 header**：默认请求头已足够，
        //    加自定义 UA 反而可能被当作指纹采集的意图。
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            // 状态码检查
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                logger.error("检查更新失败：HTTP \(http.statusCode)")
                return .failed
            }

            let payload = try JSONDecoder().decode(LookupResponse.self, from: data)

            guard let info = payload.results.first else {
                // resultCount == 0 → App 还没上架（自测阶段属正常）
                logger.notice("App Store 上查不到该 Bundle（可能尚未上架）")
                return .notOnAppStore
            }

            let latest = info.version ?? currentVersion
            if isNewer(latest, than: currentVersion) {
                logger.info("发现新版本 \(latest, privacy: .public)")
                // ⚠️ `storeURL` 可能为 nil（接口异常时）——
                // 这时仍然要告诉用户"有新版本"，只是没有跳转链接。
                return .updateAvailable(version: latest,
                                        notes: info.currentVersionReleaseNotes,
                                        storeURL: storeURL(from: info))
            }
            return .upToDate
        } catch {
            logger.error("检查更新出错：\(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    /// 从 App Store 链接里取出干净的网页地址
    ///
    /// 接口返回的 `trackViewUrl` 带 `?uo=4` 这类追踪参数，
    /// 这里剥掉 —— 我们自己生成的链接不需要任何追踪后缀。
    private static func storeURL(from info: Info) -> URL? {
        guard let raw = info.trackViewUrl,
              var components = URLComponents(string: raw) else { return nil }
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// 比较版本号：`latest` 是否比 `current` 新
    ///
    /// 只比数字段，忽略后缀（"1.0.1" vs "1.0"）与预发布标记（"1.0 beta"）。
    static func isNewer(_ latest: String, than current: String) -> Bool {
        let l = numericParts(latest)
        let c = numericParts(current)
        for i in 0..<max(l.count, c.count) {
            let lv = i < l.count ? l[i] : 0
            let cv = i < c.count ? c[i] : 0
            if lv != cv { return lv > cv }
        }
        return false
    }

    /// 提取版本号里的数字部分
    private static func numericParts(_ v: String) -> [Int] {
        v.split(separator: ".").map { part in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
    }

    // MARK: - 接口返回结构

    private struct LookupResponse: Decodable {
        let resultCount: Int
        let results: [Info]
    }

    private struct Info: Decodable {
        let version: String?
        let currentVersionReleaseNotes: String?
        let trackViewUrl: String?
    }
}

/// 当前 App 版本号
///
/// 从 Bundle 里读 `CFBundleShortVersionString`（Marketing Version）
/// 与 `CFBundleVersion`（Build），与 `project.yml` 里的
/// `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` 一致。
enum AppVersion {
    /// 展示用版本号，如 "1.0"
    static var short: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// 构建号，如 "2"
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    /// 完整展示，如 "1.0 (2)"
    static var display: String {
        "\(short) (\(build))"
    }
}
