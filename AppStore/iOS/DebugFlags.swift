import Foundation

/// 调试启动参数统一入口。
///
/// 设计目的：提审/TestFlight 用的是 **Release** 构建，而这里所有参数都包在 `#if DEBUG` 里，
/// 编译器会把分支整体剔除——最终安装包里连 `-demoMode` 这类字符串都不存在，
/// 审核员无法触发任何演示/跳过授权的入口（Guideline 2.1a）。
///
/// UI 测试跑的是 Debug 构建，因此仍可用 `-uiTesting` / `-skipNotifAuth` 等参数隔离测试数据、
/// 避开系统授权弹窗。这样既不影响自动化测试，又保证上架包干净。
enum DebugFlags {

    /// 演示模式：插入示例目的地、跳过定位权限请求（录宣传片用）
    static var isDemoMode: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-demoMode")
        #else
        return false
        #endif
    }

    /// 跳过通知授权弹窗（截图/录屏用）
    static var skipNotifAuth: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-skipNotifAuth")
        #else
        return false
        #endif
    }

    /// 冷启动直接弹出全屏闹钟页（验证闹钟 UI 用）
    static var showAlarm: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-showAlarm")
        #else
        return false
        #endif
    }

    /// 冷启动直接打开添加目的地页
    static var showAdd: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-showAdd")
        #else
        return false
        #endif
    }

    /// 关怀向导第 4 步冷启动直接把「只在时段内」预置为开，
    /// 用于验证展开后的时间选择器排版（用户报过「点开后字体超出屏幕」）。
    /// 格式：`-careWindowOn`，配合 `-careStep 3 -showAdd`。仅 Debug 构建存在。
    static var careWindowOn: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-careWindowOn")
        #else
        return false
        #endif
    }

    /// 关怀模式添加向导：冷启动直达指定步骤（0~3，验证每步排版用）
    /// 格式：`-careStep 2`。仅 Debug 构建存在。
    static var careStep: Int? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-careStep"),
              idx + 1 < args.count, let v = Int(args[idx + 1]) else { return nil }
        return min(max(v, 0), 3)
        #else
        return nil
        #endif
    }

    /// 冷启动直接弹出锁屏卡片预览页（验证卡片排版/按钮用）
    ///
    /// 预览页平时藏在「设置 → 诊断」里，UI 测试要点好几层；
    /// 调锁屏卡片排版时加这个参数一步到位。仅 Debug 构建存在。
    static var showCardPreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-showCardPreview")
        #else
        return false
        #endif
    }

    /// 冷启动直接启动一个指定距离的 Live Activity（验证锁屏/灵动岛显示用）
    ///
    /// 格式：`-showLiveActivity 5.0`
    /// 不传距离则默认 5.0 km。阶段文案按距离自动推导。
    static var liveActivityDistanceKm: Double? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-showLiveActivity") else { return nil }
        if idx + 1 < args.count, let v = Double(args[idx + 1]) { return v }
        return 5.0
        #else
        return nil
        #endif
    }

    /// **注入一个假的当前位置**（用于状态判定测试，2026-11-30）
    ///
    /// 格式：`-mockDistanceKm 0.3`
    ///
    /// ## 为什么需要
    ///
    /// 四态判定（`TripStateResolver`）是**纯距离逻辑**：
    /// - 距离 ≤ strongKm/2 → 已到达
    /// - 距离 ≤ strongKm → 快到站
    /// - 否则 → 陪伴中
    ///
    /// 这三个分支以前**没有任何自动化测试覆盖**，因为没法稳定地造出
    /// 「距离目的地 0.3km」这种定位。真实定位在测试环境里不可控。
    /// 用注入的假位置（基于第一个目的地的坐标偏移）就能确定性地覆盖每个分支。
    ///
    /// ⚠️ 仅 DEBUG 生效，Release 构建里这个参数不存在。
    static var mockDistanceKm: Double? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-mockDistanceKm") else { return nil }
        if idx + 1 < args.count, let v = Double(args[idx + 1]) { return v }
        return 0.0
        #else
        return nil
        #endif
    }

    /// **注入模拟位移序列**（仅 DEBUG，用于「是否停下」判定测试）
    ///
    /// 格式：`-mockDisplacements 300,280`（逗号分隔，单位米）
    ///
    /// 给大值 = 模拟「还在移动」；给小值 = 模拟「已经停下」。
    static var mockDisplacements: [Double]? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-mockDisplacements") else { return nil }
        guard idx + 1 < args.count else { return nil }
        return args[idx + 1].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        #else
        return nil
        #endif
    }

    /// **只开字体缩放，不切换到关怀模式界面**（仅 DEBUG）
    ///
    /// 格式：`-forceReadableFont`
    ///
    /// ## 为什么需要
    ///
    /// 切换「易读模式」（`readabilityMode`）会把**整个界面**换成关怀模式大字卡片
    /// （设置页 → `CareSettingsView`，首页 → `CareHomeView`），
    /// 所以「测字号有没有变大」的用例如果靠切换开关，
    /// 测到的其实是**另一个界面** —— 元素根本不存在，必然误报失败。
    ///
    /// 这个开关只改 `ThemeState.readable`（字号缩放的唯一开关），
    /// 界面保持不变 → 能干净地验证 `A11y.font()` 的缩放逻辑。
    static var forceReadableFont: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-forceReadableFont")
        #else
        return false
        #endif
    }

    /// **注入「用户已确认到站」状态**（仅 DEBUG）
    ///
    /// 格式：`-mockConfirmed`
    ///
    /// 用来验证「当天点过 Got it → 状态应为已到达」这条新判据。
    /// 会给**第一个真实目的地**打上今日确认标记。
    static var mockConfirmed: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-mockConfirmed")
        #else
        return false
        #endif
    }

    /// **强制目的地处于「提醒时段外」（验证时段外不启动 Live Activity）
    ///
    /// 格式：`-outsideWindow`
    /// 用来验证：时段外锁屏不显示 Live Activity，到点才显示。
    static var forceOutsideWindow: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-outsideWindow")
        #else
        return false
        #endif
    }

    /// 强制目的地处于「提醒时段内」，**忽略真实时钟**。
    ///
    /// 格式：`-forceWindow`
    ///
    /// 为什么要它：默认提醒时段是 7:00–9:00，测试一旦在上午 9 点半之后跑，
    /// 就会因为「不在时段内」而拿不到 Live Activity —— 测试结果随运行时刻漂移。
    /// 这个开关让 UI 测试**任何时候跑结果都一样**。
    static var forceWithinWindow: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-forceWindow")
        #else
        return false
        #endif
    }

    /// 地址联想自动点选第一条（验证落点链路用）
    static var autoPick: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-autoPick")
        #else
        return false
        #endif
    }

    /// UI 测试：使用内存数据容器，不污染真实数据
    static var isUITesting: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-uiTesting")
        #else
        return false
        #endif
    }

    /// 指定冷启动落在哪个 tab
    static var startTab: Int {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-startTab"), i + 1 < args.count,
           let v = Int(args[i + 1]) { return v }
        #endif
        return 0
    }

    /// 指定首页 Hachi 初始状态
    static var mascotState: MascotState? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-mascotState"), i + 1 < args.count,
           let s = MascotState(rawValue: args[i + 1]) { return s }
        #endif
        return nil
    }

    /// 预填地址搜索词（验证联想用）
    static var searchQuery: String {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-searchQuery"), i + 1 < args.count {
            return args[i + 1]
        }
        #endif
        return ""
    }

    /// 重置可读性模式为「关」（UI 测试隔离用）
    ///
    /// 可读性开关存在 UserDefaults，会跨测试保留。字号变化会改变布局，
    /// 导致依赖坐标的测试（如滑杆拖动）偏移，所以每个测试都要重置。
    static var resetReadability: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-resetReadability")
        #else
        return false
        #endif
    }

    /// UI 测试用：重置**全部**持久化状态（语言 + 易读模式 + 震动/铃声设置）
    ///
    /// ## 为什么需要它
    ///
    /// SwiftData 在 UI 测试里用的是内存容器（每次启动都干净），
    /// 但 **UserDefaults 是跨测试持久的**：
    ///
    /// | 键 | 谁写 | 谁受影响 |
    /// |----|------|---------|
    /// | `app.language` | 语言切换器 | 切到英文后，后续测试用中文文案查找元素 → 找不到 |
    /// | `readabilityEnabled` | 易读模式开关 | 字号变大 → 布局变化 → 滑杆位置/点击点失效 |
    /// | `vibrationStrength` / `soundAssist` | 设置页 | 影响持续提醒测试 |
    ///
    /// 之前 `-resetReadability` 只重置了易读模式，**语言没管**，
    /// 于是「单独跑能过、连跑就挂」——挂的还看不出跟语言有关。
    /// 实测规律：test_09 切语言后，test_10/11 连续失败；
    /// test_03 保存目的地后，test_04/05/06 连续失败。
    static var resetAllState: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-resetAllState")
        #else
        return false
        #endif
    }

    /// 强制浅色外观（UI 测试用）
    ///
    /// 模拟器上 `-UIUserInterfaceStyle` 启动参数对 SwiftUI 无效
    /// （实测两次启动都是浅色），`xcrun simctl ui` 又在 UI 测试 target 里
    /// 调不通（Process 不可用）。所以在应用侧提供一个强制开关。
    static var forceLightAppearance: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-forceLightAppearance")
        #else
        return false
        #endif
    }

    /// 强制深色外观（UI 测试用）
    static var forceDarkAppearance: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-forceDarkAppearance")
        #else
        return false
        #endif
    }

    /// 强制开启可读性模式（大字模式，UI 验证用）
    ///
    /// App 启动时会把 readabilityEnabled 重置为 false（测试隔离），
    /// defaults write 会被覆盖。这个开关放在重置逻辑之后，
    /// 让截图/验证能可靠进入大字模式。仅 DEBUG 构建可用。
    static var forceReadable: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-forceReadable")
        #else
        return false
        #endif
    }
}
