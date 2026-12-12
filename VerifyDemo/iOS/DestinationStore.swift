import Foundation
import SwiftUI

/// 提醒模式：对应 PRD F2 三档
enum AlertMode: String, CaseIterable, Identifiable {
    case strongOnly = "仅强提醒"
    case twoLevel = "两级提醒"
    case custom = "自定义"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .strongOnly: return "1km 持续震动"
        case .twoLevel: return "3km 轻震 · 1km 强震"
        case .custom: return "自定距离与强度"
        }
    }
}

/// 星期排程：位掩码，位 0=周日 … 位 6=周六（与 Calendar.component(.weekday) 对齐）
struct WeekdaySchedule: Hashable {
    var mask: Int

    static let weekdays = WeekdaySchedule(mask: 0b0111110) // 周一至周五
    static let everyday = WeekdaySchedule(mask: 0b1111111)
    static let labels = ["日", "一", "二", "三", "四", "五", "六"]

    /// weekday: 1=周日 … 7=周六
    func contains(_ weekday: Int) -> Bool {
        guard (1...7).contains(weekday) else { return false }
        return (mask & (1 << (weekday - 1))) != 0
    }

    mutating func toggle(_ weekday: Int) {
        guard (1...7).contains(weekday) else { return }
        mask ^= (1 << (weekday - 1))
    }

    /// 用于 UI 的简短描述
    var shortText: String {
        if mask == WeekdaySchedule.everyday.mask { return "每天" }
        if mask == WeekdaySchedule.weekdays.mask { return "工作日" }
        var parts: [String] = []
        for w in 1...7 where contains(w) { parts.append(Self.labels[w - 1]) }
        return parts.isEmpty ? "未选择" : "周" + parts.joined(separator: "、")
    }
}

/// 通勤时段（每个目的地独立）
struct CommuteWindow: Hashable {
    var enabled: Bool
    var start: Date
    var end: Date
    var weekdays: WeekdaySchedule   // 星期排程
    var fallbackEnabled: Bool       // 时间兜底：定位失效时按时间提醒
    var fallbackLeadMinutes: Int    // 结束前多少分钟兜底提醒

    init(enabled: Bool, start: Date, end: Date,
         weekdays: WeekdaySchedule = .weekdays,
         fallbackEnabled: Bool = true,
         fallbackLeadMinutes: Int = 10) {
        self.enabled = enabled
        self.start = start
        self.end = end
        self.weekdays = weekdays
        self.fallbackEnabled = fallbackEnabled
        self.fallbackLeadMinutes = fallbackLeadMinutes
    }
}

/// 目的地数据模型
struct Destination: Identifiable, Hashable {
    let id: UUID
    var name: String
    var address: String
    var symbol: String          // SF Symbol 名
    var tintIndex: Int
    var isEnabled: Bool
    var mode: AlertMode
    var weakKm: Double          // 弱提醒距离
    var strongKm: Double        // 强提醒距离
    var window: CommuteWindow   // 该目的地独立提醒时段

    init(id: UUID = UUID(), name: String, address: String, symbol: String,
         tintIndex: Int, isEnabled: Bool = true, mode: AlertMode = .strongOnly,
         weakKm: Double = 3.0, strongKm: Double = 1.0,
         window: CommuteWindow? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.symbol = symbol
        self.tintIndex = tintIndex
        self.isEnabled = isEnabled
        self.mode = mode
        self.weakKm = weakKm
        self.strongKm = strongKm
        // 默认早 7-9 点；也可由调用方传入具体时段
        self.window = window ?? CommuteWindow(
            enabled: true,
            start: DestinationStore.time(7, 0),
            end: DestinationStore.time(9, 0))
    }
}

/// 全局 App 状态（演示用，正式版落 SwiftData/UserDefaults）
final class DestinationStore: ObservableObject {
    static let shared = DestinationStore()

    @Published var destinations: [Destination] = DestinationStore.samples
    @Published var morning = CommuteWindow(
        enabled: true, start: DestinationStore.time(7, 0), end: DestinationStore.time(9, 0))
    @Published var evening = CommuteWindow(
        enabled: true, start: DestinationStore.time(17, 0), end: DestinationStore.time(19, 0))
    @Published var vibrationStrength: Double = 0.8
    @Published var soundAssist: Bool = false
    @Published var dynamicTypeBoost: Bool = false
    /// 时间兜底总开关：定位失效时按时间提醒（默认开）
    @Published var globalFallbackEnabled: Bool = true

    static let samples: [Destination] = [
        Destination(name: "家", address: "工业园区 · 星湖街", symbol: "house.fill",
                    tintIndex: 0, mode: .twoLevel,
                    window: CommuteWindow(enabled: true,
                                          start: DestinationStore.time(17, 30),
                                          end: DestinationStore.time(19, 30),
                                          weekdays: .everyday)),
        Destination(name: "公司", address: "工业园区 · 金鸡湖大道", symbol: "building.2.fill",
                    tintIndex: 1, mode: .strongOnly, strongKm: 1.5,
                    window: CommuteWindow(enabled: true,
                                          start: DestinationStore.time(7, 30),
                                          end: DestinationStore.time(9, 0),
                                          weekdays: .weekdays)),
        Destination(name: "学校", address: "姑苏区 · 干将路", symbol: "graduationcap.fill",
                    tintIndex: 2, mode: .strongOnly,
                    window: CommuteWindow(enabled: true,
                                          start: DestinationStore.time(7, 0),
                                          end: DestinationStore.time(8, 30),
                                          weekdays: WeekdaySchedule(mask: 0b0101010))) // 周一三五
    ]

    static func time(_ h: Int, _ m: Int) -> Date {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = h; c.minute = m; c.second = 0
        return Calendar.current.date(from: c) ?? Date()
    }

    func add(_ dest: Destination) { destinations.append(dest) }
    func remove(_ dest: Destination) { destinations.removeAll { $0.id == dest.id } }
    func toggle(_ dest: Destination) {
        guard let i = destinations.firstIndex(where: { $0.id == dest.id }) else { return }
        destinations[i].isEnabled.toggle()
    }
}
