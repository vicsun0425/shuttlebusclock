import SwiftUI

/// **全 App 配色映射表（唯一真相源）**
///
/// ## 包含两部分
///
/// 1. **基础色**（`accent` / `accentDeep` / `onAccent`）—— 主题色本身
/// 2. **状态映射**（`color(for:)` / `symbol(for:)`）—— 四个状态各用什么颜色和图标
///
/// ## 为什么放在 Shared/
///
/// 主 App 与 Widget 扩展**共用同一份代码**：
/// 锁屏卡片、灵动岛、App 徽章查的是同一张表，
/// 不会出现「App 是琥珀、锁屏是灰的」这种割裂。
///
/// ⚠️ 历史上这里有三处各写各的 switch（App 徽章 / 锁屏卡片 / 灵动岛），
/// 结果「陪伴中」在 App 里是琥珀、在锁屏上是中性灰 —— 用户反馈「配色不一致」。
/// 现在统一查表，从根上不可能再分叉。
enum AppPalette {



    // MARK: - 基础色（定义在零依赖的 ThemeColors 里，手表 target 也要用）

    // MARK: - 状态 → 颜色

    /// **状态对应的强调色**
    ///
    /// 三处共用：App 徽章 / 锁屏卡片 / 灵动岛。
    static func color(for state: MascotState, scheme: ColorScheme) -> Color {
        switch state {
        case .ready:       return ThemeColors.accent(scheme)
        case .riding:      return ThemeColors.accent(scheme)
        case .approaching: return ThemeColors.accentDeep(scheme)
        case .arrived:     return ThemeColors.accent(scheme)
        }
    }

    // MARK: - 状态 → 图标（形状通道）

    /// 状态对应的 SF Symbol
    ///
    /// ## 为什么图标要和颜色放在一起
    ///
    /// 红绿色盲用户无法靠颜色区分状态（琥珀 vs 琥珀深在某些色觉类型下差别很小）。
    /// **颜色 + 形状双重编码**才是色弱友好的正解：
    /// - 形状（点/盾/叹号/对勾）→ 完全不依赖颜色
    /// - 颜色（琥珀/琥珀深）→ 强化视觉层次
    ///
    /// 放在同一张表里，是为了避免「改了颜色忘了改图标」这种半吊子状态。
    static func symbol(for state: MascotState) -> String {
        switch state {
        case .ready:       return "circle.dotted"
        case .riding:      return "shield.lefthalf.filled"
        case .approaching: return "exclamationmark.circle.fill"
        case .arrived:     return "checkmark.circle.fill"
        }
    }


}
