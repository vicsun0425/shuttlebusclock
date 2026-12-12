import SwiftUI
import UIKit
import WidgetKit
import ActivityKit
import AppIntents

/// 锁屏 / 灵动岛上的距离显示
///
/// ⚠️ 本地化注意：Widget 扩展有**独立的 bundle**，读不到主 App 的 lproj。
/// `NSLocalizedString` 在这里会 fallback 到 Widget 自己的资源。
/// 因此这里只用**不依赖语言**的格式化（数字 + km），
/// 文案类内容（目的地名、阶段、副标题）由主 App 通过 `ContentState` 传进来，
/// 主 App 已经用 `L()` 本地化过了。
///
/// ⚠️ 动画限制（Apple 官方）：
/// Live Activity **不能播放视频 / GIF / Lottie** —— Widget 由系统渲染视图层级，
/// 你的代码不跑渲染循环；只支持 ≤2 秒的 SwiftUI 过渡，且只在数据更新时触发。
/// 所以「柴犬动态」的正确实现是：**换静态姿势图 + 交叉淡化过渡**。
///
/// ## ⚠️ 为什么这个文件的结构是「每个区域一个方法」
///
/// Swift 在**真机架构（arm64）**下对 `ActivityConfiguration` 闭包里的长表达式
/// 会**类型推断超时**，报：
/// ```
/// failed to produce diagnostic for expression; please submit a bug report
/// ```
/// 这个错误**模拟器（x86）不复现**，但 `generic/platform=iOS` 必现 ——
/// 也就是说**真机根本编译不过**，而模拟器全绿，完全看不出来。
///
/// 拆成「expanded / compact / minimal 各一个方法」后，
/// 闭包里只剩几行方法调用，复杂度降到编译器能处理的范围。
struct DistanceLiveActivity: Widget {

    /// 当前系统外观：锁屏卡片背景随深浅色变化，配色必须跟着变
    @Environment(\.colorScheme) private var colorScheme

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DistanceActivityAttributes.self) { context in
            lockScreenCard(for: context)
        } dynamicIsland: { context in
            dynamicIsland(for: context)
        }
    }

    // MARK: - 锁屏

    /// 锁屏卡片
    private func lockScreenCard(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        // 用 `init(state:destination:)` 而不是 12 个参数的位置传值 —— 同样是为了降低复杂度
        LockScreenCard(state: context.state, destination: context.attributes.destination)
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
            // 点锁屏卡片 → 打开 App 并弹整屏 Got it 页
            .widgetURL(LiveActivityDeepLink.url(destinationID: context.state.destinationID,
                                                destinationName: context.attributes.destination,
                                                distanceKm: context.state.distanceKm))
    }

    // MARK: - 灵动岛

    /// 灵动岛（展开 / 紧凑 / 极简三态）
    private func dynamicIsland(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> DynamicIsland {
        DynamicIsland {
            // ⚠️ WidgetKit 的 `DynamicIsland { }` 是 **ResultBuilder**，
            // 里面直接列多个 `DynamicIslandExpandedRegion`（不是数组、不是 ForEach）。
            //
            // ⚠️ **这三个 region 不能抽成普通方法**：
            // `DynamicIslandExpandedRegion` 不是 `View`，
            // 从普通方法返回它需要显式写出泛型参数（`DynamicIslandExpandedRegion<Label<Text, Image>>`），
            // 而 Swift 无法从 `some View` 反推 → 报
            // `requires that 'DynamicIslandExpandedRegion<...>' conform to 'View'`。
            //
            // 所以：**region 本身写在闭包里（只有几行），
            // 里面的内容抽成方法**（下面三个）—— 编译器压力够低。
            DynamicIslandExpandedRegion(.leading) {
                expandedLeading(for: context)
            }
            DynamicIslandExpandedRegion(.trailing) {
                expandedTrailing(for: context)
            }
            DynamicIslandExpandedRegion(.bottom) {
                expandedBottom(for: context)
            }
        } compactLeading: {
            compactLeading(for: context)
        } compactTrailing: {
            compactTrailing(for: context)
        } minimal: {
            minimal(for: context)
        }
        .keylineTint(distanceColor(context.state, colorScheme))
        // 点灵动岛 → 打开 App 并弹整屏 Got it 页
        .widgetURL(LiveActivityDeepLink.url(destinationID: context.state.destinationID,
                                            destinationName: context.attributes.destination,
                                            distanceKm: context.state.distanceKm))
    }

    /// 展开态左侧内容：目的地名
    private func expandedLeading(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        Label {
            Text(context.attributes.destination)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        } icon: {
            Image(systemName: "location.fill")
                .font(.system(size: 12))
                .foregroundStyle(.tint)
        }
    }

    /// 展开态右侧内容：距离数字
    private func expandedTrailing(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        Text(String(format: "%.1f", context.state.distanceKm))
            .font(.system(size: 22, weight: .bold, design: .rounded))
            .foregroundStyle(distanceColor(context.state, colorScheme))
            .contentTransition(.numericText())
    }

    /// 展开态底部内容：柴犬 + 阶段 + 副文案 + 两个按钮
    private func expandedBottom(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        VStack(spacing: 8) {
                HStack(spacing: 10) {
                    // 关怀模式：无柴犬，阶段 + 副文案字号加大
                    if !context.state.careMode {
                        MascotThumb(pose: context.state.pose, size: 40)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.state.phase)
                            .font(.system(size: context.state.careMode ? 17 : 13,
                                          weight: .semibold))
                            .foregroundStyle(distanceColor(context.state, colorScheme))
                        Text(context.state.subtitle)
                            .font(.system(size: context.state.careMode ? 14 : 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                // 灵动岛展开态按钮：已解锁手机上可直接点，不用打开 App
                //
                // ⚠️ **只有「快到站」「已到达」才显示**：
                // 「陪伴中」还没到站，显示「知道了」会让用户误清掉进行中的行程。
                if context.state.phaseKind != .riding {
                    HStack(spacing: 8) {
                        Button(intent: SnoozeArrivalIntent(
                            destinationID: context.state.destinationID,
                            destinationName: context.attributes.destination,
                            distanceKm: context.state.distanceKm)) {
                            Text(context.state.snoozeLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .background(Color.secondary.opacity(0.18))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Button(intent: AcknowledgeArrivalIntent(
                            destinationID: context.state.destinationID)) {
                            Text(context.state.gotItLabel)
                                .font(.system(size: 13, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ThemeColors.onAccent)
                        .background(ThemeColors.accent(colorScheme))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }

    /// 紧凑态左侧：柴犬缩略图（关怀模式换成定位图标，无插画）
    ///
    /// ⚠️ 关键：**图片资源必须是小尺寸版**（Widget/Assets.xcassets 里
    /// 是 96pt@3x=288px 的缩略图，不是主 App 那张 960×960）。
    /// Apple 规定：Live Activity 的图片分辨率必须 ≤ 展示区域尺寸。
    @ViewBuilder
    private func compactLeading(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        if context.state.careMode {
            Image(systemName: "location.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(distanceColor(context.state, colorScheme))
        } else {
            MascotThumb(pose: context.state.pose, size: 20)
        }
    }

    /// 紧凑态右侧：距离数字
    @ViewBuilder
    private func compactTrailing(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        Text(String(format: "%.1f", context.state.distanceKm))
            .font(.system(size: context.state.careMode ? 19 : 15,
                          weight: .bold, design: .rounded))
            .foregroundStyle(distanceColor(context.state, colorScheme))
            .contentTransition(.numericText())
    }

    /// 极简态：只留数字
    @ViewBuilder
    private func minimal(for context: ActivityViewContext<DistanceActivityAttributes>)
        -> some View {
        Text(String(format: "%.1f", context.state.distanceKm))
            .font(.system(size: context.state.careMode ? 15 : 12,
                          weight: .bold, design: .rounded))
            .foregroundStyle(distanceColor(context.state, colorScheme))
    }

    /// 阶段强调色 —— **查 `AppPalette` 统一映射表**
    ///
    /// ⚠️ 之前这里自己写了一份 switch，与 App 徽章 / 锁屏卡片各写各的 ——
    /// 结果「陪伴中」在三个界面有三个颜色。现在统一查表。
    private func distanceColor(_ state: DistanceActivityAttributes.ContentState,
                               _ scheme: ColorScheme) -> Color {
        PhaseKindAppearance.accentColor(state.phaseKind, scheme)
    }
}

@main
struct XiaoChaiWidgetBundle: WidgetBundle {
    var body: some Widget { DistanceLiveActivity() }
}

// MARK: - Preview（用于渲染验证锁屏卡片效果）

#Preview("锁屏卡片 · 陪伴中 3.2km") {
    LockScreenCardPreview(distanceKm: 3.2, phase: "陪伴中",
                          subtitle: "还有 1.8 公里到站",
                          phaseKind: .riding, pose: .riding)
}

#Preview("锁屏卡片 · 快到站 0.8km") {
    LockScreenCardPreview(distanceKm: 0.8, phase: "快到站",
                          subtitle: "柴犬抬头了，快到站了",
                          phaseKind: .approaching, pose: .alert)
}

#Preview("锁屏卡片 · 已到达") {
    LockScreenCardPreview(distanceKm: 0.0, phase: "已到达",
                          subtitle: "平安到达，柴犬松了口气",
                          phaseKind: .arrived, pose: .arrived)
}

/// 预览用的模拟卡片
struct LockScreenCardPreview: View {
    @Environment(\.colorScheme) private var colorScheme
    var distanceKm: Double
    var phase: String
    var subtitle: String
    var phaseKind: DistanceActivityAttributes.ContentState.PhaseKind
    var pose: DistanceActivityAttributes.ContentState.Pose

    private var distanceColor: Color {
        PhaseKindAppearance.accentColor(phaseKind, colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "location.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Text("示例：望江路站")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(phase)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(distanceColor.opacity(0.18)))
                    .foregroundStyle(distanceColor)
            }
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", distanceKm))
                            .font(.system(size: 40, weight: .medium, design: .rounded))
                            .foregroundStyle(distanceColor)
                        Text("km")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(pose.imageName)
                    .resizable().scaledToFill()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            ProgressView(value: phaseKind == .arrived ? 1 : max(1 - distanceKm / 5, 0.05))
                .tint(distanceColor)
        }
        .padding(16)
        .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
    }
}
