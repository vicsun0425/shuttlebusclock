import Foundation

/// Live Activity 点按深链（**主 App 与 Widget 共用**）
///
/// ## 为什么需要
///
/// Live Activity 卡片**默认点按只是把 App 打开**，不会执行任何到站逻辑 ——
/// 用户点锁屏上的距离卡片进 App 后，什么都没发生。
/// 必须给卡片挂 `widgetURL`，App 侧用 `onOpenURL` 接住，
/// 才能在「点卡片 → 进 App」这条路径上弹出整屏 Got it 页。
///
/// ## URL 格式
///
/// ```
/// xiaochai://arrival?id=<destinationID>&name=<目的地名>&km=<距离>&fallback=<0|1>
/// ```
///
/// ⚠️ Widget 扩展是独立 bundle，读不到主 App 的 lproj，
/// 所以**目的地名必须用 URL 传过去**，不能指望 Widget 端本地化。
enum LiveActivityDeepLink {
    static let scheme = "xiaochai"
    static let host = "arrival"

    /// 构造点按 URL
    static func url(destinationID: String?,
                    destinationName: String,
                    distanceKm: Double,
                    isFallback: Bool = false) -> URL {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = host
        var items: [URLQueryItem] = [
            URLQueryItem(name: "name", value: destinationName),
            URLQueryItem(name: "km", value: String(format: "%.2f", distanceKm)),
            URLQueryItem(name: "fallback", value: isFallback ? "1" : "0")
        ]
        if let destinationID, !destinationID.isEmpty {
            items.append(URLQueryItem(name: "id", value: destinationID))
        }
        comps.queryItems = items
        // force unwrap 安全：上面拼的都是固定合法组件
        return comps.url!
    }

    /// 解析 URL（主 App 侧用）
    struct Payload {
        let destinationID: UUID?
        let destinationName: String
        let distanceKm: Double
        let isFallback: Bool
    }

    /// 解析是否为到站深链；不是则返回 nil
    static func parse(_ url: URL) -> Payload? {
        guard url.scheme == scheme, url.host == host else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var map: [String: String] = [:]
        for item in items { if let v = item.value { map[item.name] = v } }
        guard let name = map["name"], !name.isEmpty else { return nil }
        let km = Double(map["km"] ?? "") ?? 0
        let id = map["id"].flatMap { UUID(uuidString: $0) }
        let fb = (map["fallback"] ?? "0") == "1"
        return Payload(destinationID: id, destinationName: name, distanceKm: km, isFallback: fb)
    }
}
