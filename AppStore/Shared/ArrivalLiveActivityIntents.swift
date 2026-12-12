import AppIntents
import Foundation

// MARK: - 锁屏 / 灵动岛按钮的 App Intents
//
// Live Activity 的锁屏界面和灵动岛展开态支持 `Button(intent:)`。
// 关键机制（Apple 官方文档）：
// - **LiveActivityIntent 在 App 进程中执行**，不是 Widget 进程 ——
//   所以 perform() 里可以直接调主 App 的单例（TripCoordinator 等）。
// - Widget 扩展仍需要能编译到这些 Intent 类型（Button(intent:) 要引用），
//   但 Widget 进程里没有主 App 单例 → 用 `#if MAIN_APP` 隔离。
//
// ⚠️ 系统限制：设备锁屏时按钮默认不可交互，用户需先 Face ID / 密码解锁
// （系统称 "authenticate to interact"）。所以能做到「不用打开 App」，
// 但做不到「锁着屏直接点一下就生效」。灵动岛展开态在已解锁手机上可直接点。

/// 到站确认：停闹铃 + 清锁屏 + 清手表，走统一的 acknowledgeArrival 收尾
struct AcknowledgeArrivalIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Got it"

    @Parameter(title: "Destination ID")
    var destinationID: String?

    init() {}

    init(destinationID: String?) {
        self.destinationID = destinationID
    }

    func perform() async throws -> some IntentResult {
#if MAIN_APP
        let id = destinationID.flatMap(UUID.init(uuidString:))
        // acknowledgeArrival 是 @MainActor 方法
        await MainActor.run {
            TripCoordinator.shared.acknowledgeArrival(destinationID: id)
        }
#endif
        return .result()
    }
}

/// 稍后提醒：停当前循环闹铃（手机 + 手表），5 分钟后由本地通知再提醒一次
struct SnoozeArrivalIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Remind me in 5 min"

    @Parameter(title: "Destination ID")
    var destinationID: String?

    @Parameter(title: "Destination name")
    var destinationName: String?

    @Parameter(title: "Distance in km")
    var distanceKm: Double?

    init() {}

    init(destinationID: String?, destinationName: String?, distanceKm: Double?) {
        self.destinationID = destinationID
        self.destinationName = destinationName
        self.distanceKm = distanceKm
    }

    func perform() async throws -> some IntentResult {
#if MAIN_APP
        await MainActor.run {
            // ⚠️ 走统一的 snoozeArrival：旧代码在这里只 `PersistentAlertService.stop()`
            // + `scheduleSnooze`，漏了通知手表 —— 手表会继续震，两端行为不一致。
            TripCoordinator.shared.snoozeArrival(
                destinationID: destinationID.flatMap(UUID.init(uuidString:)),
                name: destinationName ?? "",
                distanceKm: distanceKm ?? 0)
        }
#endif
        return .result()
    }
}
