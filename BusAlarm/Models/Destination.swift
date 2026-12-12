import Foundation
import SwiftData
import CoreLocation

/// 一个目的地（例如「家」「学校」「公司」）
/// 纯本地存储，不上传任何服务器。
@Model
final class Destination: Identifiable {
    var id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
    /// 触发提醒的距离（米）。例如 2000 表示「距家还有 2 公里时提醒」
    var triggerRadiusMeters: Double
    var isEnabled: Bool
    /// 工作日重复：位掩码，1=周日 ... 7=周六（Calendar.component(.weekday)）
    var repeatWeekdays: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        latitude: Double,
        longitude: Double,
        triggerRadiusMeters: Double = 2000,
        isEnabled: Bool = true,
        repeatWeekdays: Int = 0b1111111, // 默认每天
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.triggerRadiusMeters = triggerRadiusMeters
        self.isEnabled = isEnabled
        self.repeatWeekdays = repeatWeekdays
        self.createdAt = createdAt
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 今天是否在该目的地的工作日重复计划内
    var isActiveToday: Bool {
        let weekday = Calendar.current.component(.weekday, from: Date())
        return (repeatWeekdays & (1 << (weekday - 1))) != 0
    }

    /// 地理围栏 identifier：必须稳定且唯一，用 id.uuidString
    var regionIdentifier: String {
        "com.vic.busalarm.destination.\(id.uuidString)"
    }
}
