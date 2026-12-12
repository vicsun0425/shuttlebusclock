import Foundation
import ActivityKit

/// 验证项 V3：灵动岛 / Live Activity 能否用后台定位本地更新距离（不依赖服务器）
final class LiveActivityVerifier: ObservableObject {
    static let shared = LiveActivityVerifier()

    @Published var status = "未启动"
    @Published var currentKm: Double = 3.0

    private var activity: Activity<DistanceActivityAttributes>?

    func start() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            status = "⚠️ 系统未开启 Live Activities，去设置 → 通用 → 专注模式检查"
            return
        }
        let attributes = DistanceActivityAttributes(destination: "家")
        let state = DistanceActivityAttributes.ContentState(
            distanceKm: currentKm,
            phase: "验证中",
            updatedAt: Date()
        )
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
            status = "已启动，等待本地更新"
        } catch {
            status = "启动失败: \(error.localizedDescription)"
        }
    }

    /// 模拟后台定位刷新距离
    func updateDistance(_ km: Double) async {
        guard let activity else {
            status = "请先启动"
            return
        }
        currentKm = km
        let state = DistanceActivityAttributes.ContentState(
            distanceKm: km,
            phase: km <= 1 ? "强提醒区间" : (km <= 3 ? "弱提醒区间" : "途中"),
            updatedAt: Date()
        )
        await activity.update(ActivityContent(state: state, staleDate: nil))
        status = "已本地更新到 \(String(format: "%.1f", km)) km（无网络请求）"
    }

    func end() async {
        guard let activity else { return }
        await activity.end(ActivityContent(state: activity.content.state, staleDate: nil), dismissalPolicy: .immediate)
        self.activity = nil
        status = "已结束"
    }
}
