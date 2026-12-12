import Foundation
import SwiftUI
import SwiftData
import CoreLocation

// MARK: - 数据模型（SwiftData 持久化）

/// 提醒模式
///
/// 2026-11-28 简化：只保留「一次提醒」。原 twoLevel（3km 轻震提前提醒）是为
/// 需要提前量的人准备的预设，已取消——想提前就把提醒距离调大（例如 3km）。
/// rawValue 仍用 strongOnly，保证旧数据（含 twoLevel/custom）能兜底到本模式，
/// 无需 SwiftData 迁移。
enum AlertMode: String, CaseIterable, Identifiable, Codable {
    case once = "strongOnly"
    var id: String { rawValue }

    var localKey: String { "mode.\(rawValue)" }
    var title: String { L(localKey) }
    var subtitleLocalized: String { L("\(localKey).sub") }
}

/// 星期排程：位掩码，位 0=周一 … 位 6=周日
///
/// ⚠️ 2026-11-28 修正：原注释写「位 0=周日」但 `contains` 用 `1 << (weekday-1)`，
/// 实际是位 0=周一。两者矛盾导致 `.weekdays`（本意周一~周五）实际命中**周二~周六**。
/// 现统一为「位 0=周一」，并同步修正 `labels` 顺序与 UNCalendar 的 weekday 换算。
struct WeekdaySchedule: Hashable, Codable {
    var mask: Int
    static let weekdays = WeekdaySchedule(mask: 0b0011111)
    static let everyday = WeekdaySchedule(mask: 0b1111111)

    /// 入参约定：1=周一 … 7=周日（与 UI 展示顺序一致）
    func contains(_ weekday: Int) -> Bool {
        guard (1...7).contains(weekday) else { return false }
        return (mask & (1 << (weekday - 1))) != 0
    }
    mutating func toggle(_ weekday: Int) {
        guard (1...7).contains(weekday) else { return }
        mask ^= (1 << (weekday - 1))
    }

    /// 换成 `UNCalendarNotificationTrigger` 的 weekday：**1=周日 … 7=周六**
    ///
    /// 我们的 1=周一…7=周日 → Calendar 的 2=周一…1=周日
    /// 换算：`our == 7 ? 1 : our + 1`
    var calendarWeekdays: [Int] {
        (1...7).filter { contains($0) }.map { $0 == 7 ? 1 : $0 + 1 }
    }

    /// Calendar 的 weekday（1=周日）→ 我们的 weekday（1=周一…7=周日）
    ///
    /// 换算：`cal == 1 ? 7 : cal - 1`
    static func fromCalendarWeekday(_ cal: Int) -> Int {
        cal == 1 ? 7 : cal - 1
    }

    /// 星期缩写（周一…周日），随界面语言变化
    ///
    /// 原来硬编码中文「一二三四五六日」，英文/日文/韩文界面下会露出中文。
    /// 现在走本地化：中文「一二三…」，英文 Mon/Tue…，日文 月火水…，韩文 월화수…
    static func label(_ weekday: Int) -> String {
        L("weekday.label.\(weekday)")
    }

    var shortText: String {
        if mask == WeekdaySchedule.everyday.mask { return L("weekday.everyday") }
        if mask == WeekdaySchedule.weekdays.mask { return L("weekday.weekdays") }
        var parts: [String] = []
        for w in 1...7 where contains(w) { parts.append(WeekdaySchedule.label(w)) }
        guard !parts.isEmpty else { return L("weekday.none") }
        // 分隔符按语言习惯：中文用「、」，西文用逗号+空格
        let separator = L("weekday.separator")
        return L("weekday.prefix") + parts.joined(separator: separator)
    }
}

/// 单个目的地（持久化到 SwiftData）
@Model
final class Destination: Identifiable {
    var id: UUID
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var symbol: String
    var tintIndex: Int
    var isEnabled: Bool
    var modeRaw: String
    var weakKm: Double
    var strongKm: Double
    var windowEnabled: Bool
    var windowStart: Date
    var windowEnd: Date
    var weekdaysMask: Int
    var fallbackEnabled: Bool
    var fallbackLeadMinutes: Int
    /// 提醒方式（2026-12-01 用户提出）：true=每次到站都提醒，false=单次提醒（今天只响一次）
    ///
    /// ⚠️ 默认 **true**，这是 App 的核心价值 —— 坐地铁来回走时要反复提醒。
    /// SwiftData 对老数据会用 init 默认值填充新字段，老目的地自动获得「每次到站」，
    /// 行为与升级前接近，不会突然静音。
    var repeatAlert: Bool
    var createdAt: Date

    init(id: UUID = UUID(), name: String, address: String = "",
         latitude: Double = 0, longitude: Double = 0, symbol: String = "house.fill",
         tintIndex: Int = 0, isEnabled: Bool = true, mode: AlertMode = .once,
         weakKm: Double = 3.0, strongKm: Double = 1.0,
         // ⚠️ 默认**关闭**提醒时段：
         // 时段开启时，Live Activity（锁屏距离卡片）也受时段约束 ——
         // 时段外锁屏不显示任何东西。
         // 新用户装完 App 什么目的地都没有，若默认开 7:00–9:00，
         // 白天用就完全看不到卡片，会以为 App 没在工作。
         // 让用户主动开启更合理。
         windowEnabled: Bool = false, windowStart: Date? = nil, windowEnd: Date? = nil,
         weekdays: WeekdaySchedule = .weekdays, fallbackEnabled: Bool = true,
         fallbackLeadMinutes: Int = 10, repeatAlert: Bool = true,
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.symbol = symbol
        self.tintIndex = tintIndex
        self.isEnabled = isEnabled
        self.modeRaw = mode.rawValue
        self.weakKm = weakKm
        self.strongKm = strongKm
        self.windowEnabled = windowEnabled
        self.windowStart = windowStart ?? DestinationStore.time(7, 0)
        self.windowEnd = windowEnd ?? DestinationStore.time(9, 0)
        self.weekdaysMask = weekdays.mask
        self.fallbackEnabled = fallbackEnabled
        self.fallbackLeadMinutes = fallbackLeadMinutes
        self.repeatAlert = repeatAlert
        self.createdAt = createdAt
    }

    var mode: AlertMode { AlertMode(rawValue: modeRaw) ?? .once }
    var weekdays: WeekdaySchedule {
        get { WeekdaySchedule(mask: weekdaysMask) }
        set { weekdaysMask = newValue.mask }
    }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    var regionIdentifier: String { "com.vic.xiaochai.guard.destination.\(id.uuidString)" }
    var isConfigured: Bool { latitude != 0 || longitude != 0 }
}

/// 全局设置（UserDefaults，简单键值）
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    @Published var vibrationStrength: Double {
        didSet { UserDefaults.standard.set(vibrationStrength, forKey: "vibrationStrength") }
    }
    @Published var soundAssist: Bool {
        didSet { UserDefaults.standard.set(soundAssist, forKey: "soundAssist") }
    }
    /// 可读性模式总开关：放大字体 + 高对比度 + 加大点击区 + 色弱友好配色
    ///
    /// 2026-11-29 改造：原 `dynamicTypeBoost` 只写进 UserDefaults，全 App 零读取点，
    /// 开关拨了完全没反应。现在它真正驱动 `ThemeState`，
    /// 并由 AppTheme / A11y 统一落地。
    @Published var readabilityMode: Bool {
        didSet {
            UserDefaults.standard.set(readabilityMode, forKey: "readabilityEnabled")
            ThemeState.set(readabilityMode)
        }
    }
    @Published var globalFallbackEnabled: Bool {
        didSet { UserDefaults.standard.set(globalFallbackEnabled, forKey: "globalFallbackEnabled") }
    }

    init() {
        let u = UserDefaults.standard
        self.vibrationStrength = u.object(forKey: "vibrationStrength") as? Double ?? 0.8
        // ⚠️ 默认必须为 **true**：
        // `u.bool(forKey:)` 在键不存在时返回 false → 首次安装的用户铃声是关的，
        // 到站只有震动没有声音（用户 2026-11-29 反馈）。
        // 「到站提醒」的核心价值就是能叫醒人，铃声默认关是反直觉的。
        //
        // ⚠️ 这里**不做迁移**，迁移统一放在 XiaoChaiApp.init() ——
        // AppSettings 是懒加载单例，init 时机不确定；
        // App 启动入口才是最早、最确定的位置。
        self.soundAssist = u.object(forKey: "soundAssist") as? Bool ?? true
        self.readabilityMode = u.bool(forKey: "readabilityEnabled")
        self.globalFallbackEnabled = u.object(forKey: "globalFallbackEnabled") as? Bool ?? true
        // 启动即同步，保证首帧就是用户上次选的主题
        ThemeState.set(self.readabilityMode)
        // ⚠️ `-forceReadableFont` 必须在这里再设一次：
        // `XiaoChaiApp.init()` 里先设过一次，但 AppSettings 是**懒加载单例**，
        // 到这里才初始化 → 上面那句 `ThemeState.set(readabilityMode)`
        // 会把调试开关的值覆盖回 false。
        // 这个开关只开**字号缩放**、不换界面，专门用来验证 `A11y.font()` 的缩放。
        if DebugFlags.forceReadableFont {
            ThemeState.set(true)
        }
    }
}

/// SwiftData 容器持有者（供 App 入口注入）
final class DestinationStore: ObservableObject {
    static let shared = DestinationStore()
    private init() {}

    static func time(_ h: Int, _ m: Int) -> Date {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = h; c.minute = m; c.second = 0
        return Calendar.current.date(from: c) ?? Date()
    }
}
