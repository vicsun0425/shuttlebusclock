import Foundation
import UserNotifications
import os

private let fblog = Logger(subsystem: "com.vic.xiaochai.guard", category: "fallback")

/// 时间兜底调度器：本地通知提前排好，系统级调度，App 被杀也照响。
/// 判断前置：该不该响在调度/撤销时机决定，不在通知触发瞬间判断。
/// 围栏命中（定位正常、已到站）时撤销兜底，避免重复。
final class FallbackScheduler {
    static let shared = FallbackScheduler()
    private let center = UNUserNotificationCenter.current()
    private static let prefix = "busalarm.fallback."

    /// 兜底通知按「目的地 + 具体日期」唯一标识，每条都是一次性（repeats=false）。
    /// 这样到站时只需撤销当天那条，后续几天的兜底仍然保留——
    /// 旧实现用 repeats=true + weekday 标识，围栏一命中就把整周全删了。
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static func dayKey(_ date: Date = Date()) -> String {
        dateFormatter.string(from: date)
    }
    private static func identifier(for id: UUID, dayKey: String) -> String {
        "\(prefix)\(id.uuidString).d\(dayKey)"
    }

    /// 「今天已到站」标记：避免 App 重启后重排又把当天兜底加回来导致重复响。
    private static func arrivedKey(for id: UUID) -> String {
        "\(prefix)arrived.\(id.uuidString)"
    }
    private static func hasArrivedToday(_ id: UUID) -> Bool {
        UserDefaults.standard.string(forKey: arrivedKey(for: id)) == dayKey()
    }
    private static func markArrivedToday(_ id: UUID) {
        UserDefaults.standard.set(dayKey(), forKey: arrivedKey(for: id))
    }

    /// 全量重排：设置/数据变化时调用
    func rescheduleAll(_ destinations: [Destination], globalEnabled: Bool) async {
        var old: [String] = []
        for req in await center.pendingNotificationRequests() where req.identifier.hasPrefix(Self.prefix) {
            old.append(req.identifier)
        }
        center.removePendingNotificationRequests(withIdentifiers: old)
        fblog.info("重排兜底：全局开关=\(globalEnabled, privacy: .public) 目的地数=\(destinations.count, privacy: .public) 清掉旧=\(old.count, privacy: .public)")
        guard globalEnabled else { return }

        let cal = Calendar.current
        for dest in destinations {
            fblog.info("目的地「\(dest.name, privacy: .public)」 enabled=\(dest.isEnabled, privacy: .public) windowEnabled=\(dest.windowEnabled, privacy: .public) fallbackEnabled=\(dest.fallbackEnabled, privacy: .public) windowEnd=\(dest.windowEnd.formatted(date: .omitted, time: .shortened), privacy: .public) lead=\(dest.fallbackLeadMinutes, privacy: .public) 星期=\(dest.weekdays.shortText, privacy: .public)")
        }
        // 一次性通知不会自动重复，因此每次重排要为未来 horizonDays 天逐日排好。
        // App 每次启动/进前台都会调用 rescheduleAll，滚动补齐窗口。
        let horizonDays = 14
        for dest in destinations where dest.isEnabled && dest.windowEnabled && dest.fallbackEnabled {
            let c = cal.dateComponents([.hour, .minute], from: dest.windowEnd)
            let endMinutes = (c.hour ?? 9) * 60 + (c.minute ?? 0)
            let fb = ((endMinutes - dest.fallbackLeadMinutes) % 1440 + 1440) % 1440
            await schedule(for: dest, hour: fb / 60, minute: fb % 60, horizonDays: horizonDays)
        }
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
        fblog.info("排程完成：实际排了 \(pending.count, privacy: .public) 条兜底通知")
        for req in pending {
            if let t = req.trigger as? UNCalendarNotificationTrigger {
                let d = t.dateComponents
                fblog.info("  → \(req.identifier, privacy: .public) 触发: \(d.year ?? -1)-\(d.month ?? -1)-\(d.day ?? -1) \(d.hour ?? -1):\(d.minute ?? -1)")
            }
        }
        let settings = await center.notificationSettings()
        fblog.info("通知授权状态: authorizationStatus=\(settings.authorizationStatus.rawValue, privacy: .public) (0=未决定 1=拒绝 2=允许 3=临时)")
    }

    private func schedule(for dest: Destination, hour: Int, minute: Int, horizonDays: Int) async {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for offset in 0..<horizonDays {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let ourWeekday = WeekdaySchedule.fromCalendarWeekday(cal.component(.weekday, from: day))
            guard dest.weekdays.contains(ourWeekday) else { continue }
            // 今天已经到过站 → 跳过今天的兜底，避免重复；后续几天照常排。
            if offset == 0 && Self.hasArrivedToday(dest.id) { continue }

            let key = Self.dayKey(day)
            // ⚠️ `center.add` 的完成闭包是 @Sendable，不能在里面捕获 SwiftData 的 Destination
            // （非 Sendable）。先把要用的值取成 String，闭包里只碰 Sendable 值。
            // 这条在 Swift 5 只是警告，Swift 6 会变 error。
            let destName = dest.name
            var date = DateComponents()
            date.year = cal.component(.year, from: day)
            date.month = cal.component(.month, from: day)
            date.day = cal.component(.day, from: day)
            date.hour = hour; date.minute = minute

            let content = UNMutableNotificationContent()
            content.title = L("fallback.title")
            content.body = String(format: L("fallback.body"), destName)
            // 兜底通知触发时 App 根本没在运行，无法启动持续提醒服务，
            // 所以铃声必须靠通知本身 —— 用 30 秒长版（iOS 通知音频上限）。
            if let soundURL = Bundle.main.url(forResource: "arrival_alert_long", withExtension: "caf") {
                content.sound = UNNotificationSound(named: UNNotificationSoundName(soundURL.lastPathComponent))
            } else {
                content.sound = .default
            }
            content.categoryIdentifier = "BUS_ALARM"
            content.userInfo = ["destinationID": dest.id.uuidString,
                                "destinationName": destName,
                                "distanceKm": dest.strongKm,
                                "isFallback": true,
                                // ⚠️ 必须带上提醒方式：用户在这条通知上点「知道了」时，
                                // App 可能是冷启动、目的地列表还没加载，
                                // 协调器只能靠 userInfo 判断该不该锁死「今日门闩」。
                                "repeatAlert": dest.repeatAlert,
                                "dayKey": key]
            let request = UNNotificationRequest(
                identifier: Self.identifier(for: dest.id, dayKey: key),
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))
            // 等待 add 完成，否则紧接着的 pendingNotificationRequests 会读不到
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                center.add(request) { error in
                    if let error {
                        fblog.error("排程失败 \(destName, privacy: .public) 日期=\(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    }
                    cont.resume()
                }
            }
        }
    }

    /// 围栏命中 → 只撤销「当天」的兜底，后续几天照常兜底。
    /// 这正是用户问的「到站响过一次后，8:50 还会不会再响」的避免逻辑：
    /// 当天到站 → 撤销当天兜底，不会重复；明天没到站 → 兜底照响。
    func cancelFallback(for id: UUID) {
        let todayKey = Self.dayKey()
        let ids = [Self.identifier(for: id, dayKey: todayKey)]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        // 记录今天已到站，防止 rescheduleAll（App 重启/设置变更）把当天兜底加回来
        Self.markArrivedToday(id)
        fblog.info("到站撤销当天兜底 id=\(id.uuidString, privacy: .public) day=\(todayKey, privacy: .public)，后续日期保留")
    }
}
