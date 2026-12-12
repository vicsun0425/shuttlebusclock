import SwiftUI

/// 锁屏卡片预览
///
/// ## 为什么需要
///
/// 锁屏卡片只有**真的锁屏**才能看到，而锁屏在自动化测试里极难做到
/// （SpringBoard 的锁屏按钮不暴露给 XCUITest，`simctl`/`devicectl` 也没有锁屏命令）。
///
/// 这个预览页用**与 Widget 完全相同的视图代码**（`Shared/LiveActivityCardViews.swift`），
/// 在 App 里直接渲染出三种状态的卡片 —— 调排版时不用反复锁屏解锁。
struct LockScreenCardPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    previewCard(
                        distanceKm: 3.2, phase: L("badge.riding"),
                        // ⚠️ 用「还有 X 公里」而不是 live.sub.riding ——
                        // 运行时（TripCoordinator.phaseInfo）距离还远时走的就是这条，
                        // 预览页必须与实际表现一致，否则调排版时看的是假场景。
                        subtitle: String(format: L("live.sub.remaining"), "1.4"),
                        phaseKind: .riding, pose: .riding,
                        progress: 0.55
                    )
                    previewCard(
                        distanceKm: 0.8, phase: L("badge.approaching"),
                        subtitle: L("live.sub.approaching"), phaseKind: .approaching, pose: .alert,
                        progress: 0.88
                    )
                    previewCard(
                        distanceKm: 0.0, phase: L("badge.arrived"),
                        subtitle: L("live.sub.arrived"), phaseKind: .arrived, pose: .arrived,
                        progress: 1.0
                    )
                }
                .padding(16)
            }
            .background(AppTheme.bgTop)
            .navigationTitle(L("diag.previewTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("common.done")) { dismiss() }
                }
            }
        }
    }

    /// 一张预览卡片
    ///
    /// 锁屏卡片在真机上由系统渲染在 `secondarySystemBackground` 上，
    /// 这里用同样的底色模拟，视觉上更接近真实效果。
    private func previewCard(distanceKm: Double, phase: String, subtitle: String,
                             phaseKind: DistanceActivityAttributes.ContentState.PhaseKind,
                             pose: DistanceActivityAttributes.ContentState.Pose,
                             progress: Double) -> some View {
        LockScreenCard(
            destination: L("demo.destination"),
            distanceKm: distanceKm,
            phase: phase,
            phaseKind: phaseKind,
            progress: progress,
            subtitle: subtitle,
            pose: pose,
            destinationID: nil,
            gotItLabel: L("watch.gotIt"),
            snoozeLabel: L("alarm.snooze")
        )
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}
