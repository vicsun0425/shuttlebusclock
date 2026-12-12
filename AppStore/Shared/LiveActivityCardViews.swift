import SwiftUI
import UIKit
import AppIntents

/// 锁屏卡片的视图代码
///
/// 放在 Shared/ 里，让**主 App 和 Widget 扩展共用同一份实现**：
/// - Widget 扩展用它渲染锁屏 / 灵动岛
/// - 主 App 用它做预览页（不用锁屏就能看到效果，调试方便）
///
/// ⚠️ 本地化注意：Widget 扩展是独立 bundle，读不到主 App 的 lproj。
/// 所以这里只用**不依赖语言**的格式化（数字 + km），
/// 文案类内容（目的地名、阶段、副标题）由主 App 通过 `ContentState` 传进来。
// MARK: - 锁屏卡片

/// 锁屏 / 通知中心里的实时活动卡片
///
/// 排版（2026-11-29 重新设计）：
/// - 顶部：地点图标 + 目的地名 + 右侧阶段徽章
/// - 中部：超大距离数字（40pt）+ 副文案，右侧留给柴犬图
/// - 底部：行程进度条
struct LockScreenCard: View {
    /// 当前系统外观 —— 锁屏卡片渲染在 secondarySystemBackground 上，
    /// 背景随系统深浅色变化，所以文字/徽章配色**必须跟着变**，
    /// 否则浅色模式下对比度只有 1.6，完全不可读。
    @Environment(\.colorScheme) private var colorScheme

    /// 目的地名
    var destination: String
    /// 距离（km）
    var distanceKm: Double
    /// 阶段文案（已本地化）
    var phase: String
    /// 阶段枚举
    var phaseKind: DistanceActivityAttributes.ContentState.PhaseKind
    /// 行程进度 0~1
    var progress: Double
    /// 副文案（已本地化）
    var subtitle: String
    /// 柴犬姿势
    var pose: DistanceActivityAttributes.ContentState.Pose
    /// 目的地 ID（确认按钮用它精确清除）
    var destinationID: String?
    /// 按钮文案（主 App 已本地化后传入 —— Widget bundle 读不到主 App 的 lproj）
    var gotItLabel: String = "Got it"
    var snoozeLabel: String = "Remind me in 5 min"
    /// 关怀模式：无柴犬、超大数字的大字卡片
    var careMode: Bool = false

    /// 完整初始化器
    ///
    /// ⚠️ **必须显式写**：Swift 的规则是「一旦定义了任意 init，
    /// 编译器就不再自动生成 memberwise init」——
    /// 加了下面的 `init(state:)` 之后，位置传值的写法会全部编译失败。
    /// 预览页（`LockScreenCardPreviewSheet`）用的就是位置传值。
    init(destination: String,
         distanceKm: Double,
         phase: String,
         phaseKind: DistanceActivityAttributes.ContentState.PhaseKind,
         progress: Double,
         subtitle: String,
         pose: DistanceActivityAttributes.ContentState.Pose,
         destinationID: String?,
         gotItLabel: String,
         snoozeLabel: String,
         careMode: Bool = false) {
        self.destination = destination
        self.distanceKm = distanceKm
        self.phase = phase
        self.phaseKind = phaseKind
        self.progress = progress
        self.subtitle = subtitle
        self.pose = pose
        self.destinationID = destinationID
        self.gotItLabel = gotItLabel
        self.snoozeLabel = snoozeLabel
        self.careMode = careMode
    }

    /// 从 Live Activity 的 `ContentState` 直接构造
    ///
    /// ⚠️ **必须提供这个初始化器**：Widget 侧原本用 12 个参数的位置传值，
    /// 那种长参数列表在**真机架构（arm64）**下会让 Swift 的类型推断**超时**，
    /// 报 `failed to produce diagnostic for expression`
    /// （模拟器 x86 不复现，`generic/platform=iOS` 必现）→ **真机编译不过**。
    /// 改成从 `ContentState` 一步构造，参数数量降到 1，表达式复杂度大幅下降。
    init(state: DistanceActivityAttributes.ContentState, destination: String) {
        self.destination = destination
        self.distanceKm = state.distanceKm
        self.phase = state.phase
        self.phaseKind = state.phaseKind
        self.progress = state.progress
        self.subtitle = state.subtitle
        self.pose = state.pose
        self.destinationID = state.destinationID
        self.gotItLabel = state.gotItLabel
        self.snoozeLabel = state.snoozeLabel
        self.careMode = state.careMode
    }

    /// 点按深链：点卡片（点非按钮区域）→ 打开 App 并弹整屏 Got it 页。
    ///
    /// ⚠️ 没有它，点 Live Activity 只是把 App 打开，用户反馈「点了没反应」。
    /// 卡片里的两个按钮各自走 App Intent，不受 widgetURL 影响。
    private var tapURL: URL {
        LiveActivityDeepLink.url(destinationID: destinationID,
                                 destinationName: destination,
                                 distanceKm: distanceKm)
    }

    var body: some View {
        Group {
            if careMode {
                careCard
            } else {
                normalCard
            }
        }
        // ⚠️ `widgetURL` 是 WidgetKit 的 API，**主 App target 没有 import WidgetKit**，
        // 而本文件被主 App 与 Widget 两个 target 共用 → 直接调用会编译失败。
        // 所以深链挂在 Widget 侧（`Widget/DistanceLiveActivity.swift` 的锁屏态与灵动岛态），
        // 主 App 只是「接收方」（`ContentView.onOpenURL`）。
        #if WIDGET_EXTENSION
        .widgetURL(tapURL)
        #endif
    }

    /// 关怀模式大字卡片：柴犬图拿掉，数字放大，正文加大。
    ///
    /// 同样受锁屏高度预算约束（见 normalCard 注释）：收紧间距/内边距，
    /// 数字保留 52pt（仍明显大于普通模式 36pt），按钮放大到 18/50。
    @ViewBuilder
    private var careCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(distanceColor)
                Text(destination)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                phaseBadgeLarge
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(String(format: "%.1f", distanceKm))
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(distanceColor)
                    .contentTransition(.numericText())
                Text("km")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(subtitle)
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            ProgressView(value: clampedProgress).tint(distanceColor)
            actionButtons(fontSize: 18, minHeight: 50)
        }
        .padding(13)
        .animation(.spring(duration: 0.5, bounce: 0.2), value: distanceKm)
    }

    /// 普通模式卡片
    ///
    /// ⚠️ 高度预算（2026-12-01 用户反馈「顶部地点名和底部按钮被裁掉」）：
    /// 锁屏 Live Activity 卡片的系统可用高度有限，原版内容堆叠约 208pt：
    /// padding32 + 顶部20 + 间距36 + 中部72 + 间距12 + 进度条4 + 按钮44，
    /// 超出后被系统上下裁切。现在收紧间距/内边距、缩小数字与柴犬，
    /// 把省下的预算全部给按钮（字号 16、高度 48，比原来的 15/44 更大），
    /// 做到「内容完整不裁切 + 按钮更大」两个要求同时成立。
    @ViewBuilder
    private var normalCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            // ── 顶部：目的地 + 阶段徽章 ──
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(destination)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                phaseBadge
            }

            // ── 中部：大数字 + 柴犬 ──
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(format: "%.1f", distanceKm))
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                            .foregroundStyle(distanceColor)
                            .contentTransition(.numericText())
                        Text("km")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                MascotThumb(pose: pose, size: 52)
            }

            // ── 底部：行程进度条 ──
            ProgressView(value: clampedProgress)
                .tint(distanceColor)

            actionButtons(fontSize: 16, minHeight: 48)
        }
        .padding(12)
        .animation(.spring(duration: 0.5, bounce: 0.2), value: distanceKm)
    }

    /// 交互按钮：不用打开 App 就能确认 / 稍后提醒
    ///
    /// 系统限制：Live Activity 按钮在锁屏上需先 Face ID / 密码解锁才生效。
    ///
    /// ⚠️ **只有「快到站」和「已到达」才显示按钮**：
    /// 「守护中」表示还在路上、根本没到站，此时弹「知道了 / 5分钟后再提醒」是错的 ——
    /// 用户点「知道了」会把还没到站的行程直接清掉。而且这些按钮在深色卡片上
    /// 用 `.primary`（白）做底色会变成白底白字。
    @ViewBuilder
    private func actionButtons(fontSize: CGFloat, minHeight: CGFloat) -> some View {
        // 骑行中不显示操作按钮 —— 详见文档注释
        if phaseKind != .riding {
            HStack(spacing: 10) {
                snoozeButton(fontSize: fontSize, minHeight: minHeight)
                gotItButton(fontSize: fontSize, minHeight: minHeight)
            }
        }
    }

    /// 「5 分钟后再提醒」按钮
    ///
    /// ⚠️ **必须拆成独立方法**：`ViewBuilder` 的类型推断在**真机架构（arm64）**下
    /// 对「两个带 AppIntent 的 Button 塞进一个 HStack」这种表达式会**超时**，
    /// 报 `failed to produce diagnostic for expression`
    /// （模拟器 x86 不复现，`generic/platform=iOS` 必现）→ **真机根本编译不过**。
    /// 拆开后每个方法只管一个 Button，表达式复杂度降下来。
    private func snoozeButton(fontSize: CGFloat, minHeight: CGFloat) -> some View {
        Button(intent: SnoozeArrivalIntent(destinationID: destinationID,
                                            destinationName: destination,
                                            distanceKm: distanceKm)) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                Text(snoozeLabel)
            }
            .font(.system(size: fontSize, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: minHeight)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(Color.secondary.opacity(0.16))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// 「知道了」按钮（主行动，琥珀底）
    private func gotItButton(fontSize: CGFloat, minHeight: CGFloat) -> some View {
        Button(intent: AcknowledgeArrivalIntent(destinationID: destinationID)) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                Text(gotItLabel)
            }
            .font(.system(size: fontSize, weight: .bold))
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: minHeight)
        }
        .buttonStyle(.plain)
        .foregroundStyle(ThemeColors.onAccent)
        .background(ThemeColors.accent(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// 进度：距离越近进度越高（主 App 已用 strongKm 归一化）
    var clampedProgress: Double {
        min(max(progress, 0.02), 1.0)
    }

    /// 阶段配色 —— **统一走 App 的琥珀色主题**。
    ///
    /// ⚠️ 之前这里硬编码 `.green` / `.orange`，和 App 主题（琥珀 `#FFB020`）不一致，
    /// 用户反馈「为什么是绿色的」。现在三个阶段都用同一套琥珀系：
    /// - 已到达：琥珀（成功也用主题色，不再用系统绿）
    /// - 快到站：琥珀深一点
    /// - 守护中：中性（数字用白色，不抢视觉）
    ///
    /// `.riding` 之前返回 `.primary`（深色底上=白色），导致数字和徽章都是白的、
    /// 徽章底色也是白的 → 看起来像"白底白字"。现在改成中性灰白，徽章有可见底色。
    /// 阶段强调色 —— **查 `AppPalette` 统一映射表**
    ///
    /// ⚠️ 之前「陪伴中」用的是中性灰，而 App 徽章用的是琥珀 —— 同一状态两个颜色。
    /// 现在与 App 徽章、灵动岛查同一张表。
    var distanceColor: Color {
        PhaseKindAppearance.accentColor(phaseKind, colorScheme)
    }

    /// 阶段徽章：**图标 + 文案**（形状通道 + 文字通道）
    ///
    /// ⚠️ 与 App 徽章保持一致：两边都是「图标 + 颜色 + 文案」，
    /// 不能一个带图标一个不带 —— 那样两个界面的徽章长得不一样。
    /// 图标查 `AppPalette`，颜色查 `AppPalette`，文案由主 App 传进来。
    var phaseBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: PhaseKindAppearance.symbol(phaseKind))
                .font(.system(size: 10, weight: .bold))
            Text(phase)
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(distanceColor.opacity(0.2)))
        .foregroundStyle(distanceColor)
    }

    /// 关怀模式的大号阶段徽章（同样带图标）
    var phaseBadgeLarge: some View {
        HStack(spacing: 6) {
            Image(systemName: PhaseKindAppearance.symbol(phaseKind))
                .font(.system(size: 15, weight: .bold))
            Text(phase)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(distanceColor.opacity(0.2)))
        .foregroundStyle(distanceColor)
    }
}

// MARK: - 柴犬缩略图

/// 柴犬静态姿势图（锁屏卡片 / 灵动岛共用）
///
/// ⚠️ **Live Activity 不能播视频，也不跑动画循环** —— 系统把视图渲染成静态快照。
/// 所以这里**绝不能**用 `.id(pose) + .transition(.opacity) + .animation()`：
/// 快照渲染时视图是新插入的，transition 会停在 opacity=0 的初始帧 →
/// 柴犬整个透明消失，只留一个灰色占位块（2026-12-01 真机实测：
/// 锁屏右侧灰块 RGB(81,81,81)、灵动岛只有距离数字，全是这个原因）。
///
/// ⚠️ 加载方式改成**显式 `UIImage`**，不用 `Image(字符串名)`：
/// 后者在 Widget 扩展里解析 bundle 资源不稳定（主 App 的 MascotImageView 早已踩过并改掉）。
/// 两个 target 的资源位置不同，所以依次尝试：
/// 1. Widget 侧：Asset Catalog（`UIImage(named:)`，资源在 Assets.car）
/// 2. 主 App 侧：根目录散装 jpg（`Bundle.path`）
struct MascotThumb: View {
    let pose: DistanceActivityAttributes.ContentState.Pose
    let size: CGFloat

    /// 显式加载柴犬图，失败返回 nil 走占位分支
    private var loadedImage: UIImage? {
        let name = pose.imageName
        // Widget 扩展：图片在 Assets.car 里
        if let img = UIImage(named: name) { return img }
        // 主 App 预览：图片是 Resources 下的散装 jpg
        if let path = Bundle.main.path(forResource: name, ofType: "jpg"),
           let img = UIImage(contentsOfFile: path) { return img }
        return nil
    }

    var body: some View {
        Group {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            } else {
                // 兜底：资源真丢了也要看得出来是柴犬位，而不是一块灰色 mystery box
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(ThemeColors.accent(colorScheme).opacity(0.16))
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: size * 0.45))
                        .foregroundStyle(ThemeColors.accent(colorScheme))
                }
                .frame(width: size, height: size)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
        )
        // ⚠️ 不加 .id/.transition/.animation —— Live Activity 是静态快照，动画只会让图消失
    }

    @Environment(\.colorScheme) private var colorScheme
}

