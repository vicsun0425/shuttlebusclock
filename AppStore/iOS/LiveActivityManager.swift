import SwiftUI
import ActivityKit
import os

/// Live Activity 管理：启动 / 更新 / 结束锁屏与灵动岛上的距离显示
///
/// 之前 Widget 里的 UI 写好了，但**没有任何代码调用过 `Activity.request()`**，
/// 所以锁屏和灵动岛从来不会出现内容。这一层就是补上缺失的接线。
///
/// ### iOS 平台限制（决定了能做到什么程度）
///
/// 1. **Live Activity 必须由 App 主动 `request()` 启动**，不会自己出现。
///    本 App 在「有已启用的目的地且拿到定位」时启动，用户离开时结束。
/// 2. **后台更新不可靠**。iOS 只保证 App 在前台或因地理围栏/后台定位被唤醒时
///    能更新 Live Activity。App 完全没被唤醒时，距离数字会停在最后一次的值。
///    因此这里的策略是：
///    - 距离用**围栏事件**驱动更新（进入围栏、退出围栏）
///    - App 在前台时用**定时器**刷新距离
///    - 锁屏上永远显示「最后一次已知距离」，并标注数据时间
/// 3. **不依赖 APNs**。本地 `Activity.request()` 不需要推送能力，
///    所以本 App 没开 Push capability 也能用（代价是失去远程更新能力）。
@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()

    private var activity: Activity<DistanceActivityAttributes>?

    /// Live Activity 是否已启动
    private(set) var isActive = false
    /// 当前 Live Activity 显示的距离（诊断面板用）
    private(set) var currentDistanceKm: Double = 0
    /// 当前 Live Activity 的阶段文案（诊断面板用）
    private(set) var currentPhase: String = ""

    private let log = Logger(subsystem: "com.vic.xiaochai.guard", category: "liveactivity")

    private init() {}

    // MARK: - 启动

    /// 启动 Live Activity（已有则不重复启动）
    func start(destinationName: String, distanceKm: Double, phase: String,
                phaseKind: DistanceActivityAttributes.ContentState.PhaseKind = .riding,
                pose: DistanceActivityAttributes.ContentState.Pose = .riding,
                progress: Double = 0, subtitle: String = "",
               destinationID: String? = nil,
               gotItLabel: String = "Got it",
               snoozeLabel: String = "Remind me in 5 min",
               careMode: Bool = false) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.error("Live Activities are disabled in system settings")
            return
        }
        guard activity == nil else { return }

        let attributes = DistanceActivityAttributes(destination: destinationName)
        let state = DistanceActivityAttributes.ContentState(
            distanceKm: distanceKm,
            phase: phase,
            phaseKind: phaseKind,
            updatedAt: Date(),
            progress: progress,
            subtitle: subtitle,
            pose: pose,
            destinationID: destinationID,
            gotItLabel: gotItLabel,
            snoozeLabel: snoozeLabel,
            careMode: careMode)

        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60)),
                pushType: nil
            )
            isActive = true
            currentDistanceKm = distanceKm
            currentPhase = phase
            log.info("Live Activity started: \(destinationName, privacy: .public) \(distanceKm, privacy: .public)km phase=\(phase, privacy: .public) id=\(self.activity?.id ?? "none", privacy: .public)")
        } catch {
            // 设备不支持 / 用户关闭了「实时活动」/ 频率过高，都走这里
            isActive = false
            log.error("Live Activity start FAILED: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 查询系统里**实际存在**的 Live Activity（用于诊断）
    ///
    /// `activity` 私有属性只反映「我们认为自己启动了」，
    /// 而系统可能因为用户关闭了实时活动、或 Activity 被系统清理而不存在。
    /// 这个方法直接问 ActivityKit，是最可靠的判据。
    func systemActivityCount() -> Int {
        Activity<DistanceActivityAttributes>.activities.count
    }

    /// 系统里实际存在的 Activity 的距离（诊断面板用）
    func systemActivityDistanceKm() -> Double? {
        Activity<DistanceActivityAttributes>.activities.first?.content.state.distanceKm
    }

    // MARK: - 更新

    /// 更新距离与阶段
    func update(distanceKm: Double, phase: String,
                phaseKind: DistanceActivityAttributes.ContentState.PhaseKind = .riding,
                pose: DistanceActivityAttributes.ContentState.Pose = .riding,
                progress: Double = 0, subtitle: String = "",
                destinationID: String? = nil,
                gotItLabel: String = "Got it",
                snoozeLabel: String = "Remind me in 5 min",
                careMode: Bool = false) {
        guard let activity else { return }
        let state = DistanceActivityAttributes.ContentState(
            distanceKm: distanceKm,
            phase: phase,
            phaseKind: phaseKind,
            updatedAt: Date(),
            progress: progress,
            subtitle: subtitle,
            pose: pose,
            destinationID: destinationID,
            gotItLabel: gotItLabel,
            snoozeLabel: snoozeLabel,
            careMode: careMode)
        Task {
            await activity.update(
                ActivityContent(state: state, staleDate: Date().addingTimeInterval(15 * 60)))
        }
    }

    // MARK: - 结束

    /// 结束 Live Activity（离开目的地 / 没有可用目的地的��）
    func end(finalDistanceKm: Double? = nil, phase: String? = nil, subtitle: String? = nil) {
        // ⚠️ 不能 `guard let activity else { return }`就退出：
        // 锁屏按钮触发的 App Intent 会拉起**新的 App 进程**，此时单例里的
        // `activity` 句柄是 nil，但系统里的 Live Activity 还在。
        // 所以本地句柄没有时，改从 ActivityKit 问系统要现存 Activity 再结束。
        let targets: [Activity<DistanceActivityAttributes>] =
            activity.map { [$0] } ?? Activity<DistanceActivityAttributes>.activities
        self.activity = nil
        isActive = false
        guard !targets.isEmpty else {
            log.info("end() called but no live activity exists")
            return
        }
        Task {
            let finalState = DistanceActivityAttributes.ContentState(
                distanceKm: finalDistanceKm ?? 0,
                phase: phase ?? "",
                phaseKind: .riding,
                updatedAt: Date(),
                progress: 0,
                subtitle: subtitle ?? "",
                pose: .riding)
            for target in targets {
                await target.end(
                    ActivityContent(state: finalState, staleDate: nil),
                    dismissalPolicy: .immediate)
            }
            log.info("end() finished: \(targets.count, privacy: .public) activity(ies) dismissed")
        }
    }

    /// App 启动时清理掉上次残留的 Activity（系统重启后可能仍显示旧的）
    /// 清理系统里残留的 Live Activity
    ///
    /// ⚠️ 必须是 **async** 并被 await —— 之前是 fire-and-forget 的 Task，
    /// 调用方无法知道它什么时候结束，于是「启动新 Activity」和「结束旧 Activity」
    /// 变成竞态，新 Activity 有时被旧的那次清理误杀。
    func restoreExisting() async {
        let existing = Activity<DistanceActivityAttributes>.activities
        log.info("Cleaning up \(existing.count, privacy: .public) existing Live Activity(ies)")
        for a in existing {
            // ⚠️ ContentState 结构变了的话，旧 Activity 的数据反序列化不了，
            // 系统会报 "Activity had no descriptor" → 灵动岛一片空白。
            // 这种情况必须**结束**它重建，不能留着。
            await a.end(nil, dismissalPolicy: .immediate)
        }
        isActive = false
        activity = nil
        // 等系统真正处理完结束请求
        try? await Task.sleep(nanoseconds: 200_000_000)
    }
}
