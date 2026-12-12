import Foundation
import UIKit
import CoreLocation
import SwiftData

/// 定位服务：负责「始终」权限申请 + 地理围栏注册 + 进入围栏时回调。
///
/// 关键行为说明（这也是地理围栏的固有行为，无法绕过）：
/// - 地理围栏只在「从外进入」时触发一次；设备已停在圈内不会反复响。
/// - 想再次提醒，需要先离开圈再进入（真实乘车场景天然满足）。
/// - 半径太小（<100m）或太大（>5km）精度都会下降，建议 300m–5000m。
@MainActor
final class LocationService: NSObject, ObservableObject {
    static let shared = LocationService()

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var locationPermissionDescription: String = "尚未申请定位权限"
    /// 最近一次定位误差（米），用于 UI 提示精度
    @Published var lastHorizontalAccuracy: CLLocationAccuracy?

    /// 进入某个目的地围栏时触发。闭包传回目的地的 id。
    var onEnterDestination: ((UUID) -> Void)?

    private let manager = CLLocationManager()

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        // 关键：允许后台位置更新，否则锁屏/后台无法触发围栏
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = true
        authorizationStatus = manager.authorizationStatus
        refreshPermissionDescription()
    }

    /// 申请定位权限。iOS 会先弹「使用期间」，用户选了之后系统有机会再升级到「始终」；
    /// 若用户只给了「使用期间」，UI 会引导去设置里手动改为「始终」。
    func requestWhenInUseAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    /// 打开系统设置页（用户需要手动选「始终」+ 打开「精确位置」）
    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    var needsAlwaysPermission: Bool {
        if #available(iOS 14.0, *) {
            return authorizationStatus != .authorizedAlways
        } else {
            return authorizationStatus != .authorizedAlways
        }
    }

    /// 用当前所有启用的目的地，重建地理围栏。
    /// 注意：iOS 单 App 最多监听 20 个区域，这里做上限保护。
    func syncRegions(with destinations: [Destination]) {
        // 先移除不再需要监听的围栏
        let desiredIDs = Set(
            destinations
                .filter { $0.isEnabled && $0.isActiveToday && $0.triggerRadiusMeters >= 100 }
                .map { $0.regionIdentifier }
        )
        for region in manager.monitoredRegions {
            if !desiredIDs.contains(region.identifier) {
                manager.stopMonitoring(for: region)
            }
        }

        // 再添加 / 更新（最多 20 个）
        for dest in destinations.prefix(20) where desiredIDs.contains(dest.regionIdentifier) {
            let radius = min(max(dest.triggerRadiusMeters, 100), 5000)
            let region = CLCircularRegion(
                center: dest.coordinate,
                radius: radius,
                identifier: dest.regionIdentifier
            )
            region.notifyOnEntry = true
            region.notifyOnExit = false
            if !manager.monitoredRegions.contains(where: { $0.identifier == region.identifier }) {
                manager.startMonitoring(for: region)
            }
        }
    }

    /// 测试用：前台模拟进入某个目的地（真机调试时方便验证通知链路）
    func simulateEntry(for destinationID: UUID) {
        onEnterDestination?(destinationID)
    }

    private func refreshPermissionDescription() {
        switch authorizationStatus {
        case .notDetermined:
            locationPermissionDescription = "尚未申请定位权限"
        case .denied, .restricted:
            locationPermissionDescription = "定位被拒绝，需在设置中开启"
        case .authorizedWhenInUse:
            locationPermissionDescription = "仅「使用期间」——锁屏时无法提醒，请改为「始终」"
        case .authorizedAlways:
            locationPermissionDescription = "已开启「始终」——锁屏也能提醒 ✅"
        @unknown default:
            locationPermissionDescription = "未知权限状态"
        }
    }
}

// MARK: - CLLocationManagerDelegate
extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorizationStatus = manager.authorizationStatus
            self.refreshPermissionDescription()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard let circle = region as? CLCircularRegion else { return }
        let prefix = "com.vic.busalarm.destination."
        guard circle.identifier.hasPrefix(prefix) else { return }
        let uuidString = String(circle.identifier.dropFirst(prefix.count))
        guard let id = UUID(uuidString: uuidString) else { return }

        Task { @MainActor in
            self.onEnterDestination?(id)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let accuracy = locations.last?.horizontalAccuracy else { return }
        Task { @MainActor in
            self.lastHorizontalAccuracy = accuracy
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 定位失败时静默处理；UI 不崩溃即可。生产版可接入 MetricKit 观测。
    }
}
