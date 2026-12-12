import Foundation
import CoreLocation
import os
import SwiftData
import UIKit

/// 真实定位服务：管理「始终」权限 + 地理围栏 + 进入事件回调。
/// 系统级围栏在 App 后台/被回收时仍能唤醒；用户主动强退则 iOS 不再回调（平台限制）。
@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let log = Logger(subsystem: "com.vic.xiaochai.guard", category: "location")
    static let shared = LocationService()

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    /// 最近一次收到的位置（nil = 还没拿到过定位）
    @Published var currentLocation: CLLocation?
    /// 最后一次位置更新的时间（用于判断数据是否过期）
    @Published var locationUpdatedAt: Date?
    /// **最近的连续位移序列**（米），旧的在前
    ///
    /// 用于判定「是否已停下」—— 连续几次位移都很小就说明没在移动。
    /// 比 `CLLocation.speed` 可靠得多（速度是差分算出来的，噪声被放大）。
    /// 详见 `TripStateResolver.isStationary` 的说明。
    private(set) var recentDisplacementsMeters: [Double] = []
    /// 位移序列的最大长度（只保留最近几个，够判定即可）
    private let maxDisplacementSamples = 4
    /// 上一次定位，用于计算位移
    private var lastLocationForDisplacement: CLLocation?

    /// 当前注册中的围栏数量（诊断面板用）
    var monitoredRegionCount: Int { manager.monitoredRegions.count }

    /// 围栏注册失败的原因（诊断面板用）
    @Published var lastRegionError: String?

    /// 是否正在持续接收定位更新（自己维护，`CLLocationManager.isUpdatingLocation`
    /// 在 MainActor 上下文里访问不安全）
    private(set) var isUpdating = false

    /// 进入目的地围栏时回调（传目的地 id）
    var onEnterDestination: ((UUID) -> Void)?
    /// 离开起点围栏时回调（用于行程门控）
    var onExitOrigin: ((UUID) -> Void)?

    /// 收到新定位时回调（由 MainActor 上下文调用）
    ///
    /// ⚠️ 这是「时段结束自动清锁屏卡片」的关键链路：
    /// App 在后台时 SwiftUI 的 `.onChange(of: currentLocation)` 不再触发，
    /// 而本 App 有 `UIBackgroundModes: location`，后台仍会收到定位更新。
    /// 在这里直接驱动 TripCoordinator 刷新，后台也能按当前时段判断要不要结束卡片。
    var onLocationUpdate: ((CLLocation) -> Void)?

    private let manager = CLLocationManager()

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = true
        authorizationStatus = manager.authorizationStatus
        // 已经有权限的话（比如用户之前授权过、重启 App），立刻启动定位更新
        if authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse {
            isUpdating = true
            manager.startUpdatingLocation()
            manager.requestLocation()
        }
    }

    /// 请求「始终定位」
    ///
    /// ⚠️ iOS 的规则：系统**不会自动**从「使用期间」升级到「始终」。
    /// 正确流程是两步：
    ///   1. 先 requestWhenInUseAuthorization() → 系统弹「使用期间」
    ///   2. 用户授权后，**再调一次** requestAlwaysAuthorization() → 系统才弹「始终」升级框
    ///
    /// 之前只做了第 1 步就以为完事了，导致用户永远停留在「使用期间」，
    /// 而「使用期间」下 App 被切到后台就收不到地理围栏回调 —— 现象正是
    /// 「锁屏后到站没震动没铃声」。
    func requestAlwaysAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined:
            log.info("Location auth not determined, requesting When In Use")
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            // 关键：用户已同意「使用期间」，现在才请求升级到「始终」
            log.info("Got When In Use, requesting Always upgrade")
            manager.requestAlwaysAuthorization()
        case .authorizedAlways:
            log.info("Already authorized Always")
        case .denied, .restricted:
            log.error("Location auth denied/restricted, guide user to Settings")
        @unknown default:
            break
        }
    }

    /// 启动实时定位更新（**必须在有定位权限时调用**）
    ///
    /// ## 为什么必须有这个方法
    ///
    /// `locationManager(_:didUpdateLocations:)` 回调实现了，但**全工程从来没有
    /// 任何地方调用 `startUpdatingLocation()`** —— 回调永远不会被触发，
    /// `currentLocation` 永远是 nil。
    ///
    /// 后果（用户 2026-11-29 诊断面板看到红叉）：
    /// - 「实时位置」永远显示「暂无位置 ❌」
    /// - 状态推导（还有多远 / 要不要快到站）**没有数据来源**
    /// - Live Activity 的距离**永远是初始值**，不会随行程更新
    ///
    /// iOS 的规则：只有用户授权定位后，`startUpdatingLocation()` 才会真正下发位置；
    /// 未授权时调用会**静默失败**（不崩溃、也不报错），所以必须做状态判断。
    func startUpdatingIfAuthorized() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard !isUpdating else { return }
            log.info("Starting location updates")
            isUpdating = true
            manager.startUpdatingLocation()
            // 再主动要一次当前位置，让 UI 立刻有数据（不必等下一次移动）
            manager.requestLocation()
        case .notDetermined, .denied, .restricted:
            // 未授权时调用 startUpdatingLocation 不会报错，但也不会有数据 ——
            // 这种情况只能等用户授权后再启动（见 locationManagerDidChangeAuthorization）
            break
        @unknown default:
            break
        }
    }

    /// 停止定位更新（省电；App 不需要实时位置时用）
    func stopUpdating() {
        guard isUpdating else { return }
        isUpdating = false
        manager.stopUpdatingLocation()
        log.info("Stopped location updates")
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    var needsAlwaysPermission: Bool { authorizationStatus != .authorizedAlways }

    /// 用当前所有启用的目的地重建围栏（上限 20 个）
    func syncRegions(with destinations: [Destination]) {
        let desired = Set(destinations.filter {
            $0.isEnabled && $0.isConfigured
        }.map(\.regionIdentifier))

        for region in manager.monitoredRegions {
            if let circle = region as? CLCircularRegion,
               circle.identifier.hasPrefix(Self.destPrefix),
               !desired.contains(circle.identifier) {
                manager.stopMonitoring(for: region)
            }
        }

        for dest in destinations.filter({ $0.isEnabled && $0.isConfigured }).prefix(20) {
            let radius: CLLocationDistance = CLLocationDistance(min(max(dest.strongKm * 1000, 300), 5000))
            let region = CLCircularRegion(
                center: dest.coordinate,
                radius: radius,
                identifier: dest.regionIdentifier
            )
            region.notifyOnEntry = true
            // 🔴 **2026-12-09 修复：必须开 notifyOnExit。**
            // 旧代码写死 false，但 `didExitRegion` 回调和
            // `TripCoordinator.didExitDestination`（解除「本趟门闩」的唯一入口）
            // 都是**存在的** —— 也就是说这套「离开→重新上膛」逻辑从来没被触发过。
            // 后果：用户点完「知道了」后门闩永远不解除，
            // 「每次到站」退化成「一趟只响一次」，而进程重启又会把它重新上膛，
            // 表现就是提醒行为完全不可预测。
            region.notifyOnExit = true

            // ⚠️ 已存在的围栏也要检查坐标/半径是否变了。
            // 旧代码只判断「有没有这个 id」，用户改了地址位置或提醒距离后，
            // 围栏不会重新注册 → 系统里还是旧坐标、旧半径的围栏。
            if let existing = manager.monitoredRegions.first(where: {
                $0.identifier == region.identifier
            }) as? CLCircularRegion {
                let sameCenter = existing.center.latitude == dest.coordinate.latitude
                    && existing.center.longitude == dest.coordinate.longitude
                if abs(existing.radius - radius) < 1 && sameCenter {
                    continue   // 完全一致，不用重注册
                }
                manager.stopMonitoring(for: existing)
            }

            // ⚠️ CLLocationManager 没有「围栏注册失败」的回调 API
            // （只有 requestWhenInUseAuthorization 才有 completion handler）。
            // iOS 注册围栏失败时（权限不足 / 坐标无效 / 数量超限）会**静默失败**，
            // 用户看到的现象是「到站了但没震动没铃声」，而日志里什么都没有。
            // 唯一可靠的检测手段是注册后核对系统里的围栏数量（见下方日志），
            // 所以这里记一个「已尝试注册」的标记，供诊断面板比对。
            manager.startMonitoring(for: region)
        }

        // 全部注册完后核对一遍：期望几个、实际几个。
        // ⚠️ 这是检测「围栏静默注册失败」的唯一可靠手段 ——
        // CLLocationManager 没有注册失败的回调。
        // 数量不符通常意味着：定位权限不是「始终」、坐标无效、或超过系统围栏上限。
        let expected = destinations.filter { $0.isEnabled && $0.isConfigured }.prefix(20).count
        let actual = manager.monitoredRegions.filter { $0.identifier.hasPrefix(Self.destPrefix) }.count
        log.info("围栏同步完成：期望 \(expected, privacy: .public) 个，实际 \(actual, privacy: .public) 个，授权=\(self.authorizationStatus.rawValue, privacy: .public)")
        Task { @MainActor in
            if expected != actual {
                let reasonKey = self.authorizationStatus == .authorizedAlways
                    ? "diag.regionFail.coord"
                    : "diag.regionFail.perm"
                self.lastRegionError = "\(L("diag.regionMismatch"))：\(expected) / \(actual)（\(L(reasonKey))）"
            } else {
                self.lastRegionError = nil
            }
        }
    }

    /// 围栏 identifier 前缀。
    ///
    /// ⚠️ 必须 `nonisolated`：`didEnterRegion` / `didExitRegion` 是 CLLocationManagerDelegate 的
    /// `nonisolated` 回调，在里面引用 main actor 隔离的静态属性，Swift 5 只是警告、
    /// **Swift 6 会直接变 error**。它是个编译期常量，没有任何 actor 状态依赖，标 nonisolated 零风险。
    nonisolated static let destPrefix = "com.vic.xiaochai.guard.destination."

    /// 判断「当前时刻」是否落在目的地的提醒时段内。
    ///
    /// 「只在设定时段提醒」这个开关以前只对时间兜底生效，围栏到站提醒是全天候的——
    /// 用户设了 7:00–9:00 却在下午 3 点到站也会响。2026-11-28 补上这个判断。
    ///
    /// 跨零点（22:00–6:00）也能正确处理。
    static func isWithinWindow(_ dest: Destination, at date: Date = Date()) -> Bool {
        // 调试：强制判定为「时段外」，用来验证 Live Activity 的时段约束
        #if DEBUG
        if DebugFlags.forceOutsideWindow { return false }
        // 调试：强制判定为「时段内」，让 UI 测试不随运行时刻漂移
        if DebugFlags.forceWithinWindow { return true }
        #endif
        guard dest.windowEnabled else { return true }
        let cal = Calendar.current
        let now = cal.dateComponents([.hour, .minute, .weekday], from: date)
        let start = cal.dateComponents([.hour, .minute], from: dest.windowStart)
        let end = cal.dateComponents([.hour, .minute], from: dest.windowEnd)
        let nowMin = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        let startMin = (start.hour ?? 0) * 60 + (start.minute ?? 0)
        let endMin = (end.hour ?? 0) * 60 + (end.minute ?? 0)

        // 星期：我们的 1=周一…7=周日；Calendar 的 weekday=1=周日…7=周六
        let ourWeekday = WeekdaySchedule.fromCalendarWeekday(now.weekday ?? 1)
        guard dest.weekdays.contains(ourWeekday) else { return false }

        if startMin <= endMin {
            return nowMin >= startMin && nowMin <= endMin
        } else {
            // 跨零点：22:00–6:00 的后半天属于「下一个日历日的开始时段」
            if nowMin >= startMin { return true }
            if nowMin <= endMin {
                // 00:00–06:00 属于「昨天开始的时段」，星期要往前推一天
                let prev = ourWeekday == 1 ? 7 : ourWeekday - 1
                return dest.weekdays.contains(prev)
            }
            return false
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorizationStatus = manager.authorizationStatus
            self.log.info("定位授权变化 → \(manager.authorizationStatus.rawValue, privacy: .public)")
            // 用户刚同意「使用期间」→ 顺势请求升级到「始终」
            // （系统只在这个时机才弹升级框）
            if manager.authorizationStatus == .authorizedWhenInUse {
                self.requestAlwaysAuthorization()
            }
            // 拿到权限后立刻启动定位更新 ——
            // 否则 didUpdateLocations 永远不会触发，currentLocation 永远是 nil
            self.startUpdatingIfAuthorized()
        }
    }

    /// **注入模拟位置**（仅 DEBUG，用于状态判定测试）
    ///
    /// 按「距第一个目的地指定距离」反算一个坐标，绕过真实定位。
    /// 四态判定（`TripStateResolver`）是纯距离逻辑，
    /// 没有这个钩子就无法确定性地测出每个分支。
    ///
    /// - Parameters:
    ///   - coordinate: 目的地坐标（用来算偏移方向）
    ///   - distanceKm: 距该目的地的距离（km）
    func applyMockLocation(near coordinate: CLLocationCoordinate2D, distanceKm: Double) {
        // 往正北偏移 distanceKm（约 111.32 km / 度），够用且比用经度简单
        let meters = distanceKm * 1000.0
        let dLat = meters / 111_320.0
        let mock = CLLocation(latitude: coordinate.latitude + dLat,
                              longitude: coordinate.longitude)
        currentLocation = mock
        locationUpdatedAt = Date()
        onLocationUpdate?(mock)
        log.info("Mock location applied: \(distanceKm, privacy: .public)km from destination")
    }

    /// **注入模拟的位移序列**（仅 DEBUG，用于「是否停下」的判定测试）
    ///
    /// 用来覆盖「还在移动」和「已经停下」两种情况：
    /// - 模拟移动：位移序列给大值（如 300m、280m）
    /// - 模拟停下：位移序列给小值（如 10m、5m）
    func applyMockDisplacements(_ meters: [Double]) {
        recentDisplacementsMeters = Array(meters.suffix(maxDisplacementSamples))
        log.info("Mock displacements applied: \(meters.count, privacy: .public) samples")
    }

    /// 记录本次定位相对上一次的位移（米）
    private func recordDisplacement(to latest: CLLocation) {
        if let prev = lastLocationForDisplacement {
            let d = latest.distance(from: prev)
            recentDisplacementsMeters.append(d)
            if recentDisplacementsMeters.count > maxDisplacementSamples {
                recentDisplacementsMeters.removeFirst(recentDisplacementsMeters.count - maxDisplacementSamples)
            }
        }
        lastLocationForDisplacement = latest
    }

    /// 收到新位置
    ///
    /// 之前根本没实现这个回调 —— App 从未拿到过实时坐标，
    /// 导致「距离多远」「要不要快到站」这类判断没有数据来源。
    /// 现在记录最近一次位置，供状态推导与 Live Activity 使用。
    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.currentLocation = latest
            self.recordDisplacement(to: latest)
            self.locationUpdatedAt = Date()
            // 后台定位更新时也能刷新 Live Activity：
            // 时段一过，refreshLiveActivity 里的 enabled 为空 → 立刻 end 掉锁屏卡片。
            // （前台靠 ContentView 的 onChange，后台靠这里，两条链路互补。）
            self.onLocationUpdate?(latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard let id = UUID(uuidString: String(region.identifier.dropFirst(Self.destPrefix.count))),
              region.identifier.hasPrefix(Self.destPrefix) else { return }
        Task { @MainActor in self.onEnterDestination?(id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier.hasPrefix(Self.destPrefix),
              let id = UUID(uuidString: String(region.identifier.dropFirst(Self.destPrefix.count))) else { return }
        Task { @MainActor in self.onExitOrigin?(id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
