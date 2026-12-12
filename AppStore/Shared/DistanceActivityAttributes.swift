import Foundation
import SwiftUI
import ActivityKit

/// `PhaseKind` 的视觉映射（**放在 struct 外**）
///
/// ⚠️ 为什么不在 enum 体内：
/// ① `PhaseKind` 声明了 `Codable` 合成，在 enum 体内再加方法
///    会让 arm64 下的类型推断出问题（报 `Consecutive declarations`）；
/// ② 放这里可以避免 `AppPalette` ↔ `DistanceActivityAttributes` 互相依赖 ——
///    同一个 target 里两条互相依赖的泛型链会让 Swift 类型推断**超时**，
///    `failed to produce diagnostic for expression` → **真机编译不过**。
/// Live Activity 的数据结构
///
/// ⚠️ Widget 扩展是独立 bundle，**读不到主 App 的 lproj**。
/// 所以文案类内容（目的地名、阶段）必须由主 App 本地化后传进来；
/// 图标选择则靠结构化的 `phaseKind`，不靠匹配文案字符串
/// （否则切到英文界面时图标会选错）。
struct DistanceActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distanceKm: Double
        /// 阶段文案（已由主 App 用 L() 本地化）
        var phase: String
        /// 阶段枚举：Widget 侧靠它选图标
        var phaseKind: PhaseKind
        var updatedAt: Date
        /// 行程进度 0~1（1 = 即将到达）
        ///
        /// 用于锁屏卡片底部的进度条 —— 只靠数字看不出「走了多少」，
        /// 加一条进度条信息量立刻上一个台阶。
        var progress: Double
        /// 副文案（已由主 App 本地化，如「还有 1.8 公里到站」）
        var subtitle: String
        /// 柴犬姿势：Widget 侧靠它选静态图
        ///
        /// ⚠️ Live Activity **不能播放视频/GIF/Lottie**（Apple 限制：
        /// Widget 与 Live Activity 由系统渲染视图层级，代码不跑渲染循环；
        /// 只支持 ≤2 秒的 SwiftUI 过渡，且只在数据更新时触发）。
        /// 所以「动态」的正确实现是：**换静态图 + 交叉淡化过渡**。
        var pose: Pose

        // MARK: - 锁屏交互按钮所需数据
        //
        // Live Activity 的锁屏按钮走 App Intent，参数必须在 ContentState 里带齐：
        // Widget 扩展读不到主 App 的单例，也无法本地化，所以 id 和文案都由主 App
        // 在 start/update 时算好传进来（静态默认值仅用于 end() 的终态兜底）。

        /// 目的地 UUID 字符串：确认按钮靠它精确清除这一个目的地
        var destinationID: String? = nil
        /// 「知道了」按钮文案（主 App 已本地化）
        var gotItLabel: String = "Got it"
        /// 「稍后提醒」按钮文案（主 App 已本地化）
        var snoozeLabel: String = "Remind me in 5 min"

        /// 关怀模式：锁屏/灵动岛切到大字卡片布局（无柴犬、超大数字）
        /// 由主 App 按 settings.readabilityMode 传入；Widget bundle 读不到主 App 单例。
        var careMode: Bool = false

        enum PhaseKind: String, Codable, Hashable {
            case riding       // 守护中
            case approaching  // 快到站
            case arrived      // 已到达
        }

        /// 柴犬姿势（对应工程里的 mascot_A1/A6/A7/A8 素材）
        enum Pose: String, Codable, Hashable {
            case ready      // A1 待命中
            case riding     // A7 陪伴中
            case alert      // A8 快到站
            case arrived    // A6 已到达

            /// 对应的静态图文件名（Widget bundle 里的资源）
            ///
            /// ⚠️ **必须走 Asset Catalog**（`Widget/Assets.xcassets/`），
            /// 散装 jpg 找不到 → 灵动岛渲染成空白。
            ///
            /// 2026-11-30 更新：原 A2（趴卧打盹）、A3（趴卧抬头）已废弃 ——
            /// 趴卧素材的眉斑是深褐色的（与定稿原图的浅奶油橘不符），
            /// 且四个状态现已全部改为坐姿。改用 A7（陪伴中）、A8（快到站）。
            var imageName: String {
                // ⚠️ **走 `MascotSlot`，不自己维护映射表**。
                //
                // 之前这里是**第二份**状态→素材映射（App 侧的 `MascotState.imageName`
                // 是第三份）—— 换素材要改三处，漏一个就会出现「首页是新的、锁屏是旧的」。
                // 现在 `MascotSlot` 已在 Shared/ 里，App 与 Widget 共用同一份真相源。
                //
                // `Pose.alert` 对应 App 的 `.approaching`（快到站）——
                // 两边枚举名不同（Widget 侧叫 alert 更贴近"警觉"），这里做一次映射。
                switch self {
                case .ready:   return MascotSlot.stillImage(for: .ready)
                case .riding:  return MascotSlot.stillImage(for: .riding)
                case .alert:   return MascotSlot.stillImage(for: .approaching)
                case .arrived: return MascotSlot.stillImage(for: .arrived)
                }
            }
        }
    }

    /// 目的地名称（用户自定义或已本地化的示例名，由主 App 传入）
    var destination: String

    /// ContentState 结构版本号
    ///
    /// ## 为什么需要
    ///
    /// 改了 `ContentState` 的字段（比如加 pose / progress / subtitle）后，
    /// **旧版本创建的 Activity 会反序列化失败** ——
    /// 系统日志报 `ChronoCore.PlatterContentError(code: Activity had no descriptor.)`，
    /// 表现是灵动岛/锁屏**一片空白**（Activity 在，但渲染不出来）。
    ///
    /// 这个字段让新旧 Activity 可区分：
    /// App 启动时发现系统里的 Activity 版本号不是当前版本 → 直接结束掉重建，
    /// 而不是让它带着坏数据留在灵动岛上。
    var stateVersion: Int = Self.currentStateVersion

    /// 当前 ContentState 版本号
    ///
    /// ⚠️ **每次修改 ContentState 的字段都要 +1**，
    /// 这样发布后老用户手机上残留的旧 Activity 会被自动清理重建。
    /// v3：新增 destinationID / gotItLabel / snoozeLabel（锁屏交互按钮）
    /// v4：新增 careMode（关怀模式大字卡片布局）
    static let currentStateVersion = 4
}
