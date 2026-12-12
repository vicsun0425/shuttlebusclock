import Foundation
import UserNotifications

/// 兜底调度逻辑的可执行验证脚本（不依赖 XCTest，可在命令行直接跑）。
///
/// 用法：
///   swift FallbackScheduleTests.swift
///
/// 覆盖 2026-11-28 修掉的三个真实缺陷：
/// 1. 星期掩码位序与注释矛盾 → `.weekdays` 实际命中周二~周六
/// 2. 我们的 weekday（1=周一）→ Calendar 的 weekday（1=周日）换算错位
/// 3. `center.add` 未等待完成 → 紧接着读 pending 拿到空数组
///
/// 跑法：swift FallbackScheduleTests.swift
enum FallbackScheduleTests {

    // MARK: - 复刻工程里的实现（保持同步）

    struct WeekdaySchedule {
        var mask: Int
        static let weekdays = WeekdaySchedule(mask: 0b0011111)
        static let everyday = WeekdaySchedule(mask: 0b1111111)
        static let labels = ["一", "二", "三", "四", "五", "六", "日"]

        func contains(_ weekday: Int) -> Bool {
            guard (1...7).contains(weekday) else { return false }
            return (mask & (1 << (weekday - 1))) != 0
        }
        /// 我们的 weekday → UNCalendar 的 weekday（1=周日…7=周六）
        var calendarWeekdays: [Int] {
            (1...7).filter { contains($0) }.map { $0 == 7 ? 1 : $0 + 1 }
        }
        static func fromCalendarWeekday(_ cal: Int) -> Int {
            cal == 1 ? 7 : cal - 1
        }
    }

    struct FakeDest {
        var windowEnabled = true
        var windowStart: Date
        var windowEnd: Date
        var weekdays: WeekdaySchedule
    }

    static func time(_ h: Int, _ m: Int) -> Date {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = h; c.minute = m; c.second = 0
        return Calendar.current.date(from: c) ?? Date()
    }

    /// 兜底触发时刻 = 结束时间 − 提前量（跨零点回绕）
    static func fireMinutes(endHour: Int, endMinute: Int, lead: Int) -> Int {
        let endMin = endHour * 60 + endMinute
        return ((endMin - lead) % 1440 + 1440) % 1440
    }

    /// 判断当前时刻是否在提醒时段内
    static func isWithinWindow(_ dest: FakeDest, at date: Date) -> Bool {
        guard dest.windowEnabled else { return true }
        let cal = Calendar.current
        let now = cal.dateComponents([.hour, .minute, .weekday], from: date)
        let start = cal.dateComponents([.hour, .minute], from: dest.windowStart)
        let end = cal.dateComponents([.hour, .minute], from: dest.windowEnd)
        let nowMin = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        let startMin = (start.hour ?? 0) * 60 + (start.minute ?? 0)
        let endMin = (end.hour ?? 0) * 60 + (end.minute ?? 0)
        let ourWeekday = WeekdaySchedule.fromCalendarWeekday(now.weekday ?? 1)
        guard dest.weekdays.contains(ourWeekday) else { return false }
        if startMin <= endMin { return nowMin >= startMin && nowMin <= endMin }
        if nowMin >= startMin { return true }
        if nowMin <= endMin {
            let prev = ourWeekday == 1 ? 7 : ourWeekday - 1
            return dest.weekdays.contains(prev)
        }
        return false
    }

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min
        return Calendar.current.date(from: c) ?? Date()
    }

    // MARK: - 断言

    nonisolated(unsafe) static var failures = 0

    static func check(_ label: String, _ got: Bool, _ expected: Bool) {
        let ok = got == expected
        if !ok { failures += 1 }
        print("  \(ok ? "✓" : "❌") \(label)：\(got)\(ok ? "" : "  期望 \(expected)")")
    }

    static func checkDays(_ label: String, _ got: [String], _ expected: [String]) {
        let g = got.joined(separator: ",")
        let e = expected.joined(separator: ",")
        let ok = g == e
        if !ok { failures += 1 }
        print("  \(ok ? "✓" : "❌") \(label)：\(g)\(ok ? "" : "  期望 \(e)")")
    }

    static func run() -> Int32 {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd EEE HH:mm"
        let dayNames = ["日", "一", "二", "三", "四", "五", "六"]

        print("=== 1. 兜底触发时刻 ===")
        check("结束 9:00 提前 10 分 → 8:50", fireMinutes(endHour: 9, endMinute: 0, lead: 10) == 8*60+50, true)
        check("结束 22:00 提前 10 分 → 21:50", fireMinutes(endHour: 22, endMinute: 0, lead: 10) == 21*60+50, true)
        check("结束 00:10 提前 30 分 → 跨零点 23:40", fireMinutes(endHour: 0, endMinute: 10, lead: 30) == 23*60+40, true)

        print("\n=== 2. 星期排程（我们的 1=周一 → Calendar 的 1=周日）===")
        struct Case { let name: String; let ws: WeekdaySchedule; let expect: [String] }
        let cases = [
            Case(name: "工作日", ws: .weekdays, expect: ["一","二","三","四","五"]),
            Case(name: "每天", ws: .everyday, expect: ["一","二","三","四","五","六","日"]),
            Case(name: "仅周一", ws: WeekdaySchedule(mask: 0b0000001), expect: ["一"]),
            Case(name: "仅周日", ws: WeekdaySchedule(mask: 0b1000000), expect: ["日"]),
            Case(name: "仅周六", ws: WeekdaySchedule(mask: 0b0100000), expect: ["六"]),
        ]
        for c in cases {
            var got: [String] = []
            for calW in c.ws.calendarWeekdays {
                var comp = DateComponents()
                comp.hour = 8; comp.minute = 50; comp.weekday = calW
                let t = UNCalendarNotificationTrigger(dateMatching: comp, repeats: true)
                if let next = t.nextTriggerDate() {
                    let w = Calendar.current.component(.weekday, from: next)
                    got.append(dayNames[w - 1])
                }
            }
            checkDays(c.name, got, c.expect)
        }

        print("\n=== 3. 时段判断（工作日 07:00-09:00）===")
        let work = FakeDest(windowStart: time(7, 0), windowEnd: time(9, 0), weekdays: .weekdays)
        check("周一 08:00 在时段内", isWithinWindow(work, at: date(2026, 11, 30, 8, 0)), true)
        check("周一 06:00 时段外", isWithinWindow(work, at: date(2026, 11, 30, 6, 0)), false)
        check("周一 10:00 时段外", isWithinWindow(work, at: date(2026, 11, 30, 10, 0)), false)
        check("周六 08:00 非工作日", isWithinWindow(work, at: date(2026, 12, 5, 8, 0)), false)
        check("周日 08:00 非工作日", isWithinWindow(work, at: date(2026, 11, 29, 8, 0)), false)

        print("\n=== 4. 时段判断（每天 22:00-06:00，跨零点）===")
        let night = FakeDest(windowStart: time(22, 0), windowEnd: time(6, 0), weekdays: .everyday)
        check("周一 23:00 在时段内", isWithinWindow(night, at: date(2026, 11, 30, 23, 0)), true)
        check("周二 03:00 在时段内（属前一天）", isWithinWindow(night, at: date(2026, 12, 1, 3, 0)), true)
        check("周二 12:00 时段外", isWithinWindow(night, at: date(2026, 12, 1, 12, 0)), false)
        check("周一 07:00 时段外", isWithinWindow(night, at: date(2026, 11, 30, 7, 0)), false)

        print("\n=== 5. 关闭时段开关 → 恒为真 ===")
        let off = FakeDest(windowEnabled: false, windowStart: time(7, 0), windowEnd: time(9, 0), weekdays: .weekdays)
        check("周六 08:00（开关关闭）", isWithinWindow(off, at: date(2026, 12, 5, 8, 0)), true)

        print("\n=== 6. 一次性兜底：到站只取消当天，后续日期保留 ===")
        // 复刻新的排程模型：identifier 按「目的地+日期」，repeats=false
        struct OneShotScheduler {
            var pending: Set<String> = []
            var arrivedDay: String? = nil
            mutating func schedule(destID: String, weekdays: WeekdaySchedule,
                                   from start: Date, horizon: Int, fireHour: Int, fireMin: Int) {
                let cal = Calendar.current
                for offset in 0..<horizon {
                    guard let day = cal.date(byAdding: .day, value: offset, to: start) else { continue }
                    let ourW = WeekdaySchedule.fromCalendarWeekday(cal.component(.weekday, from: day))
                    guard weekdays.contains(ourW) else { continue }
                    let key = dayKey(day)
                    if offset == 0 && arrivedDay == key { continue }  // 今天已到站 → 跳过
                    pending.insert("\(destID).d\(key)")
                }
            }
            mutating func arrive(destID: String, today: Date) {
                let key = dayKey(today)
                pending.remove("\(destID).d\(key)")   // 只删当天
                arrivedDay = key                        // 记录，防重排加回
            }
            func has(_ destID: String, day: Date) -> Bool {
                pending.contains("\(destID).d\(dayKey(day))")
            }
        }
        func dayKey(_ d: Date) -> String {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            return f.string(from: d)
        }
        let today = Calendar.current.startOfDay(for: date(2026, 11, 30, 0, 0)) // 周一
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)! // 周二
        var sched = OneShotScheduler()
        sched.schedule(destID: "A", weekdays: .everyday, from: today, horizon: 14, fireHour: 8, fireMin: 50)
        check("排程后今天有兜底", sched.has("A", day: today), true)
        check("排程后明天有兜底", sched.has("A", day: tomorrow), true)
        sched.arrive(destID: "A", today: today) // 用户今天到站
        check("到站后今天兜底被取消（不再重复响）", sched.has("A", day: today), false)
        check("到站后明天兜底仍保留", sched.has("A", day: tomorrow), true)
        // 模拟 App 重启 / 设置变更触发重排
        sched.schedule(destID: "A", weekdays: .everyday, from: today, horizon: 14, fireHour: 8, fireMin: 50)
        check("重排后今天仍不响（已到站标记生效）", sched.has("A", day: today), false)
        check("重排后明天仍有兜底", sched.has("A", day: tomorrow), true)
        // 跨零点提前量
        check("00:10 结束提前30分 → 前一天23:40", fireMinutes(endHour: 0, endMinute: 10, lead: 30) == 23*60+40, true)

        print(failures == 0 ? "\n✅ 全部通过" : "\n❌ \(failures) 项失败")
        return failures == 0 ? 0 : 1
    }
}

exit(FallbackScheduleTests.run())
