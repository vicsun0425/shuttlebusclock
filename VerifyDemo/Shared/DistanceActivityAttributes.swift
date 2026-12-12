import Foundation
import ActivityKit

struct DistanceActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distanceKm: Double
        var phase: String
        var updatedAt: Date
    }

    var destination: String
}
