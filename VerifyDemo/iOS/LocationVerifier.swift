import Foundation
import CoreLocation
import UserNotifications
import UIKit

/// 验证项 V1：地理围栏在 App 后台/被系统回收/被用户强退后能否唤醒并通知
final class LocationVerifier: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationVerifier()

    @Published var authorizationText = "未请求"
    @Published var lastEvent = "—"
    @Published var monitoredRegionText = "无"

    private let manager = CLLocationManager()
    private let regionID = "verify-home"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        refreshAuthorization()
    }

    func requestAlwaysAuthorization() {
        manager.requestAlwaysAuthorization()
        // iOS 13+ 先请求 When In Use，系统再弹 Always
        manager.requestWhenInUseAuthorization()
    }

    func refreshAuthorization() {
        let status = manager.authorizationStatus
        authorizationText = "\(status.rawValue)（4=始终 / 3=使用期间）"
    }

    /// 以当前位置为中心注册 500m 围栏
    func registerFenceAtCurrentLocation() {
        guard let location = manager.location else {
            lastEvent = "⚠️ 还没有定位，请先点「开始持续定位」并走到室外"
            return
        }
        let region = CLCircularRegion(
            center: location.coordinate,
            radius: 500,
            identifier: regionID
        )
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
        monitoredRegionText = "半径 500m @ \(String(format: "%.4f", location.coordinate.latitude)), \(String(format: "%.4f", location.coordinate.longitude))"
        lastEvent = "围栏已注册，现在走出 500m，再走回来"
    }

    func startContinuousLocation() {
        manager.startUpdatingLocation()
        lastEvent = "持续定位已开启（耗电，仅验证用）"
    }

    func stopContinuousLocation() {
        manager.stopUpdatingLocation()
        lastEvent = "持续定位已停止，围栏仍由系统监控"
    }

    func clearFence() {
        manager.monitoredRegions.forEach { manager.stopMonitoring(for: $0) }
        monitoredRegionText = "无"
        lastEvent = "围栏已清除"
    }

    func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "验证通知链路"
        content.body = "如果你看到这条，通知权限和声音正常"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "verify-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                DispatchQueue.main.async { self.lastEvent = "通知失败: \(error.localizedDescription)" }
            }
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        refreshAuthorization()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // 持续定位只为让 manager.location 有值，界面不刷新，避免刷屏
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        recordRegionEvent("进入围栏", region: region)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        recordRegionEvent("离开围栏", region: region)
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        lastEvent = "围栏监控失败: \(error.localizedDescription)"
    }

    private func recordRegionEvent(_ title: String, region: CLRegion) {
        let text = "\(title) @ \(formatDate(Date()))"
        lastEvent = text
        let content = UNMutableNotificationContent()
        content.title = "V1 围栏触发"
        content.body = text
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "region-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}
