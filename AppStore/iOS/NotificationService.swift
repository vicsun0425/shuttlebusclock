import Foundation
import UserNotifications
import AudioToolbox
import os

/// 本地通知服务：到站提醒 + 兜底 + 通知内操作。全部本地，无网络。
@MainActor
final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private let log = Logger(subsystem: "com.vic.xiaochai.guard", category: "notify")

    enum Action {
        static let gotIt = "GOT_IT"
        static let snooze = "SNOOZE_5MIN"
        static let category = "BUS_ALARM"
    }

    /// 通知 identifier 前缀。
    ///
    /// ⚠️ **必须用稳定 id**（目的地 id 唯一），不能用时间戳：
    /// 旧代码是 `busalarm.now.<id>.<时间戳>`，每次触发都新增一条，
    /// 于是通知中心里堆一串、声音叠一串，撤销时也撤不干净。
    private enum Prefix {
        static let now = "busalarm.now."
        static let snooze = "busalarm.snooze."
    }

    @Published var authorizationGranted = false
    /// 通知点击后要展示的全屏提醒
    @Published var activeAlert: ArrivalAlert?

    /// 统一设置全屏提醒（**带去重**）
    ///
    /// ⚠️ 为什么要去重：`ArrivalAlert.id` 每次都是新的 UUID，
    /// 所以「前台围栏到站已经弹了全屏页」之后，用户又点那条通知时，
    /// `fullScreenCover(item:)` 会因为 item 变了而**重新弹一遍** ——
    /// 用户看到全屏页闪一下又重来，很突兀。
    ///
    /// 判定规则：同一个 destinationID + 同样的阶段语义 → 视为同一个提醒，不重复弹。
    func presentAlert(destinationName: String,
                      distanceKm: Double,
                      destinationID: UUID,
                      isFallback: Bool,
                      repeatAlert: Bool = true) {
        if let cur = activeAlert,
           cur.destinationID == destinationID,
           cur.isFallback == isFallback,
           abs(cur.distanceKm - distanceKm) < 0.05 {
            // 同一个提醒已经在展示中 → 不打断
            return
        }
        activeAlert = ArrivalAlert(destinationName: destinationName,
                                   distanceKm: distanceKm,
                                   destinationID: destinationID,
                                   isFallback: isFallback,
                                   repeatAlert: repeatAlert)
    }

    struct ArrivalAlert: Identifiable, Equatable {
        let id = UUID()
        let destinationName: String
        let distanceKm: Double
        let destinationID: UUID
        let isFallback: Bool
        /// 提醒方式：true=每次到站，false=单次（今天只响一次）
        ///
        /// ⚠️ 必须带进整屏页：点「稍后提醒」排出的新通知要在 userInfo 里带上它，
        /// 否则用户在那条通知上点「知道了」时，冷启动的协调器拿不到目的地对象，
        /// 就无法判断该不该锁死「今日门闩」。
        let repeatAlert: Bool
        static func == (a: ArrivalAlert, b: ArrivalAlert) -> Bool { a.id == b.id }
    }

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            authorizationGranted = granted
            if granted { registerCategories() }
            return granted
        } catch { return false }
    }

    private func registerCategories() {
        // 🔴 **「知道了」不能带 `.foreground`**：
        // 带了它，点按钮会把 App 拉到前台；而旧代码在 didReceive 里
        // 对「非 snooze 的任何动作」都会 `presentAlert(...)` ——
        // 结果就是「点了 Got it → App 被拉起 → 又弹一遍整屏提醒页」。
        // 不带 `.foreground` 时系统在后台处理这个动作，
        // 正好适合「只停掉提醒、不打断用户」。
        let gotIt = UNNotificationAction(identifier: Action.gotIt,
                                         title: L("watch.gotIt"),
                                         options: [])
        let snooze = UNNotificationAction(identifier: Action.snooze,
                                          title: L("alarm.snooze"),
                                          options: [])
        let category = UNNotificationCategory(identifier: Action.category,
                                              actions: [gotIt, snooze],
                                              intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// 快到站提醒横幅
    ///
    /// 🔴 **2026-12-09 修复：通知本身不再挂声音。**
    /// 旧代码给通知挂了 30 秒的 `arrival_alert_long.caf`，同时
    /// `PersistentAlertService` 又在循环播放 7.5 秒的短版 —— **两路声音叠在一起**。
    /// 更糟的是：通知声音是**系统级**的，
    /// - 点「知道了」只能停掉 App 自己的播放器，停不掉系统正在播的通知声音；
    /// - 上划掉 App 也一样，进程被杀了但系统声音继续响到 30 秒结束。
    /// 这正是用户说的「点了 Got it 还在响」「划掉程序还在响」。
    ///
    /// 现在声音**只由 `PersistentAlertService` 一处负责**：
    /// 它随进程存在（点 Got it / 划掉 App 都会立刻停），
    /// 通知只负责在锁屏/通知中心「看得见」。
    func fireArrivalAlert(name: String, distanceKm: Double, destinationID: UUID,
                          isFallback: Bool = false, repeatAlert: Bool = true) {
        let content = UNMutableNotificationContent()
        if isFallback {
            content.title = L("fallback.title")
            content.body = String(format: L("fallback.body"), name)
        } else {
            content.title = String(format: L("alarm.title"), name)
            content.body = L("alarm.getOff")
        }
        // ⚠️ 故意不设 content.sound —— 理由见上方注释。
        content.categoryIdentifier = Action.category
        content.userInfo = ["destinationID": destinationID.uuidString,
                            "destinationName": name,
                            "distanceKm": distanceKm,
                            "isFallback": isFallback,
                            "repeatAlert": repeatAlert]
        // 稳定 id：同一目的地重复触发会**替换**旧通知，不会堆叠
        let request = UNNotificationRequest(
            identifier: Prefix.now + destinationID.uuidString,
            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [log] error in
            if let error {
                log.error("到站通知添加失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 撤销某个目的地的**所有**即时通知与稍后提醒（待发 + 已送达）
    ///
    /// 「知道了」必须调用它：否则 5 分钟后的 snooze、通知中心里残留的横幅
    /// 都会在用户确认之后继续冒出来。
    func cancelAlerts(for id: UUID) {
        let center = UNUserNotificationCenter.current()
        let prefixes = [Prefix.now + id.uuidString, Prefix.snooze + id.uuidString]
        Task { @MainActor in
            let pending = await center.pendingNotificationRequests()
            let delivered = await center.deliveredNotifications()
            let ids = Set(pending.map(\.identifier) + delivered.map(\.request.identifier))
                .filter { identifier in prefixes.contains { identifier.hasPrefix($0) } }
            guard !ids.isEmpty else { return }
            center.removePendingNotificationRequests(withIdentifiers: Array(ids))
            center.removeDeliveredNotifications(withIdentifiers: Array(ids))
            log.info("已撤销目的地 \(id.uuidString, privacy: .public) 的 \(ids.count, privacy: .public) 条通知")
        }
    }

    /// 「立即测试」：完整走一遍到站提醒链路
    ///
    /// PRD F3 要求提供这个入口（非通勤时段也能验证完整提醒链路），
    /// 之前一直没实现，导致用户只能真的走到目的地才能验证功能是否正常 ——
    /// 这是「核心功能不起作用」难以自查的直接原因。
    ///
    /// 这里**不是**假动画：调用的是和真实到站完全相同的
    /// `fireArrivalAlert`（同一份通知内容）。差别只有两点：
    /// 1. 距离用当前真实距离（没有定位时用设定的强提醒距离）
    /// 2. 不撤销兜底通知（测试不该影响真实排程）
    @MainActor
    func fireTestAlert(destinationName: String, distanceKm: Double) async -> Bool {
        // 先确认通知权限 —— 没权限的话 add 会静默失败，
        // 用户会以为「测试也没反应」，等于白测。
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else {
            log.error("立即测试失败：通知未授权（status=\(settings.authorizationStatus.rawValue, privacy: .public)）")
            return false
        }

        fireArrivalAlert(name: destinationName,
                         distanceKm: distanceKm,
                         destinationID: UUID(),
                         isFallback: false,
                         repeatAlert: true)
        log.info("立即测试已触发：\(destinationName, privacy: .public) \(distanceKm, privacy: .public) km")
        return true
    }

    func scheduleSnooze(name: String, distanceKm: Double, destinationID: UUID,
                        repeatAlert: Bool = true) {
        let content = UNMutableNotificationContent()
        content.title = L("alarm.snooze")
        content.body = String(format: L("alarm.accessibility.distance"), distanceKm)
        content.sound = .default
        content.categoryIdentifier = Action.category
        content.userInfo = ["destinationID": destinationID.uuidString,
                            "destinationName": name,
                            "distanceKm": distanceKm,
                            "isFallback": false,
                            "repeatAlert": repeatAlert]
        let request = UNNotificationRequest(
            identifier: Prefix.snooze + destinationID.uuidString,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false))
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier

        // ⚠️ 即便 userInfo 不完整，也必须停掉持续提醒 ——
        // 否则用户点「知道了」却停不下来，会被一直震动。
        guard let idStr = info["destinationID"] as? String, let id = UUID(uuidString: idStr),
              let name = info["destinationName"] as? String else {
            await MainActor.run { TripCoordinator.shared.suspendAlert() }
            return
        }
        let km = info["distanceKm"] as? Double ?? 0
        let isFb = info["isFallback"] as? Bool ?? false
        let repeatAlert = info["repeatAlert"] as? Bool ?? true

        await MainActor.run {
            switch action {
            case Action.gotIt:
                // 🔴 「知道了」= 真正的确认收尾：停闹铃 + 清锁屏 + 清手表 + 撤销通知 + 落门闩。
                // 旧代码这里只 `stop()` 然后 `presentAlert(...)` ——
                // 停完又弹一遍整屏页，且门闩没落盘，所以立刻又会响。
                TripCoordinator.shared.acknowledgeArrival(destinationID: id,
                                                          suppressToday: !repeatAlert)
            case Action.snooze:
                TripCoordinator.shared.snoozeArrival(destinationID: id, name: name,
                                                     distanceKm: km, repeatAlert: repeatAlert)
            case UNNotificationDismissActionIdentifier:
                // 用户只是把横幅划走 —— 不代表确认到站，不做任何状态变更。
                // 持续提醒继续，直到用户明确点「知道了」。
                break
            default:
                // 点通知本体（默认动作）：停掉手机+手表的循环闹铃，弹出整屏提醒页，
                // 用户在整屏页上点「知道了」才走真正的确认。
                TripCoordinator.shared.suspendAlert()
                NotificationService.shared.presentAlert(
                    destinationName: name, distanceKm: km, destinationID: id,
                    isFallback: isFb, repeatAlert: repeatAlert)
            }
        }
    }
}
