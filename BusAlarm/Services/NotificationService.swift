import Foundation
import UserNotifications
import AudioToolbox

/// 通知服务：本地通知（锁屏横幅 + 声音）+ 震动 + 通知内快捷操作。
/// 全部本地执行，无网络、无推送服务器。
@MainActor
final class NotificationService: NSObject {
    static let shared = NotificationService()

    /// 通知操作 identifier
    enum Action {
        static let gotIt = "GOT_IT"
        static let snooze = "SNOOZE_5MIN"
        static let category = "BUS_ALARM"
    }

    @Published var authorizationGranted: Bool = false
    /// 当前需要展示的「全屏滑动关闭」提醒（用户点击通知横幅后置位）
    @Published var activeAlert: ArrivalAlert?

    struct ArrivalAlert: Identifiable {
        let id = UUID()
        let destinationName: String
        let distanceKm: Double
        let destinationID: UUID
    }

    /// 用户点了通知（横幅点击 或「知道了」）时，展示 App 内全屏提醒页
    var onNotificationOpened: ((ArrivalAlert) -> Void)?

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() async {
        let options: UNAuthorizationOptions = [.alert, .sound, .badge]
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: options)
            authorizationGranted = granted
            if granted { registerCategories() }
        } catch {
            authorizationGranted = false
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationGranted = settings.authorizationStatus == .authorized
        if authorizationGranted { registerCategories() }
    }

    private func registerCategories() {
        let gotIt = UNNotificationAction(
            identifier: Action.gotIt,
            title: "知道了",
            options: [.foreground]
        )
        let snooze = UNNotificationAction(
            identifier: Action.snooze,
            title: "5 分钟后再提醒",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Action.category,
            actions: [gotIt, snooze],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// 触发「到家了」提醒。由地理围栏进入事件调用。
    /// - Parameters:
    ///   - destinationName: 目的地名称，如「家」
    ///   - distanceKm: 触发时的距离文本，如「2.0」
    ///   - destinationID: 目的地 id，供「稍后提醒」复用
    func fireArrivalAlert(destinationName: String, distanceKm: Double, destinationID: UUID) {
        // 1) 震动：触发瞬间在前台/后台唤醒窗口内调用有效
        AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))

        // 2) 本地通知：锁屏横幅 + 提示音
        let content = UNMutableNotificationContent()
        content.title = "快到\(destinationName)了 🚏"
        content.body = "距离\(destinationName)约 \(String(format: "%.1f", distanceKm)) 公里，准备下车啦"
        content.sound = UNNotificationSound(named: UNNotificationSoundName("busalarm.wav"))
        content.categoryIdentifier = Action.category
        content.userInfo = [
            "destinationID": destinationID.uuidString,
            "destinationName": destinationName,
            "distanceKm": distanceKm
        ]

        let request = UNNotificationRequest(
            identifier: "busalarm.\(destinationID.uuidString).\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil // 立即触发
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[BusAlarm] 通知投递失败: \(error.localizedDescription)")
            }
        }

        // 3) 同一目的地的旧「稍后提醒」取消，避免堆叠
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: ["busalarm.snooze.\(destinationID.uuidString)"]
        )
    }

    /// 「5 分钟后再提醒」：投递一条延时本地通知
    func scheduleSnooze(destinationName: String, distanceKm: Double, destinationID: UUID) {
        let content = UNMutableNotificationContent()
        content.title = "再次提醒：快到\(destinationName)了"
        content.body = "距离\(destinationName)约 \(String(format: "%.1f", distanceKm)) 公里"
        content.sound = UNNotificationSound(named: UNNotificationSoundName("busalarm.wav"))
        content.categoryIdentifier = Action.category
        content.userInfo = [
            "destinationID": destinationID.uuidString,
            "destinationName": destinationName,
            "distanceKm": distanceKm
        ]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 300, repeats: false)
        let request = UNNotificationRequest(
            identifier: "busalarm.snooze.\(destinationID.uuidString)",
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - UNUserNotificationCenterDelegate
extension NotificationService: UNUserNotificationCenterDelegate {
    /// App 在前台时也显示横幅（而不是静默）
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// 用户点了通知里的操作按钮
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let idString = info["destinationID"] as? String,
              let id = UUID(uuidString: idString),
              let name = info["destinationName"] as? String else { return }
        let km = info["distanceKm"] as? Double ?? 0

        await MainActor.run {
            switch response.actionIdentifier {
            case Action.snooze:
                NotificationService.shared.scheduleSnooze(
                    destinationName: name,
                    distanceKm: km,
                    destinationID: id
                )
            default:
                // 点横幅 / 点「知道了」→ 展示 App 内全屏滑动关闭提醒
                let alert = ArrivalAlert(
                    destinationName: name,
                    distanceKm: km,
                    destinationID: id
                )
                NotificationService.shared.activeAlert = alert
                NotificationService.shared.onNotificationOpened?(alert)
            }
        }
    }
}
