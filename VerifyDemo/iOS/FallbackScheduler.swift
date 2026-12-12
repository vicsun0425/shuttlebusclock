import Foundation
import UserNotifications

/// 时间兜底调度器。
///
/// 设计要点（对应调研结论）：
/// 1. 兜底通知用 UNCalendarNotificationTrigger 提前排好，系统级调度，App 被杀也照响——这是唯一可靠的兜底。
/// 2. 通知触发的那一刻 App 多半没在运行，所以「该不该响」的判断必须前置到调度/撤销时机，不能放进通知回调。
/// 3. 围栏命中（说明定位正常、已到站）时撤销兜底通知，避免重复响。
/// 4. 「是否已出发」的门控由起点围栏的离开事件驱动：离开家 → 标记行程开始 → 才允许兜底响。
///    纯本地实现无法在通知触发瞬间读实时位置，所以用「进入时间窗时是否出门」作为近似门控。
///
/// 注意：本文件是验证工程里的调度实现；正式版需接真实 CLLocationManager 与起点坐标（见上架审查报告）。
final class FallbackScheduler {
    static let shared = FallbackScheduler()

    private let center = UNUserNotificationCenter.current()

    /// 通知 identifier 规则：便于按目的地精确撤销
    private static func identifier(for destID: UUID, weekday: Int) -> String {
        "busalarm.fallback.\(destID.uuidString).w\(weekday)"
    }
    private static let prefix = "busalarm.fallback."

    // MARK: - 权限

    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    // MARK: - 排程

    /// 为一个目的地排兜底通知：每个选中的星期各一条，重复触发。
    /// - Parameters:
    ///   - destination: 目的地（含时段、星期、兜底配置）
    ///   - fallbackHour/minute: 由「结束时间 - 提前量」算出，调用方传入以避免 Date 时区歧义
    func scheduleFallback(for destination: Destination,
                          atHour fallbackHour: Int, minute fallbackMinute: Int) {
        guard destination.isEnabled,
              destination.window.enabled,
              destination.window.fallbackEnabled else { return }

        // 先清掉这个目的地所有星期的旧兜底，避免重复
        cancelFallback(for: destination.id)

        for weekday in 1...7 where destination.window.weekdays.contains(weekday) {
            var date = DateComponents()
            date.hour = fallbackHour
            date.minute = fallbackMinute
            date.weekday = weekday   // 1=周日 … 7=周六，与 Calendar 一致
            let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)

            let content = UNMutableNotificationContent()
            content.title = "小柴提醒：该下车了吗？"
            content.body = "到\(destination.name)的时间快到了，如果还在车上，准备下车啦"
            content.sound = UNNotificationSound.default
            content.categoryIdentifier = "BUS_ALARM"
            content.userInfo = [
                "destinationID": destination.id.uuidString,
                "destinationName": destination.name,
                "source": "fallback"
            ]

            let request = UNNotificationRequest(
                identifier: Self.identifier(for: destination.id, weekday: weekday),
                content: content,
                trigger: trigger
            )
            center.add(request) { error in
                if let error = error {
                    print("[FallbackScheduler] 排程失败: \(error.localizedDescription)")
                }
            }
        }
    }

    /// 全量重排：设置变化时调用。
    func rescheduleAll(_ destinations: [Destination], globalEnabled: Bool) async {
        // 先移除所有兜底通知，避免残留
        let oldIDs = await pendingFallbackIdentifiers()
        center.removePendingNotificationRequests(withIdentifiers: oldIDs)

        guard globalEnabled else { return }

        let cal = Calendar.current
        for dest in destinations {
            guard dest.isEnabled, dest.window.enabled, dest.window.fallbackEnabled else { continue }
            let endComponents = cal.dateComponents([.hour, .minute], from: dest.window.end)
            let endMinutes = (endComponents.hour ?? 9) * 60 + (endComponents.minute ?? 0)
            let fallbackMinutes = endMinutes - dest.window.fallbackLeadMinutes
            let normalized = ((fallbackMinutes % 1440) + 1440) % 1440
            scheduleFallback(for: dest,
                             atHour: normalized / 60,
                             minute: normalized % 60)
        }
    }

    // MARK: - 撤销（门控的核心）

    /// 围栏命中（定位正常、已到站）→ 撤销该目的地的兜底，避免重复提醒。
    func cancelFallback(for destID: UUID) {
        let ids = (1...7).map { Self.identifier(for: destID, weekday: $0) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        // 同时移除已经投递但还在通知中心的（锁屏可能还没划掉）
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// 读取当前所有兜底通知 identifier（用于全量清理）
    private func pendingFallbackIdentifiers() async -> [String] {
        let requests = await center.pendingNotificationRequests()
        return requests.map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
    }

    /// 查询当前已排程的兜底数量（供设置页状态显示）
    func pendingCount() async -> Int {
        let requests = await center.pendingNotificationRequests()
        return requests.filter { $0.identifier.hasPrefix(Self.prefix) }.count
    }
}
