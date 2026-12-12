import SwiftUI
import WidgetKit
import ActivityKit

struct DistanceLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DistanceActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 6) {
                Text("距 \(context.attributes.destination) 还有")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f km", context.state.distanceKm))
                    .font(.system(size: 34, weight: .medium))
                Text(context.state.phase)
                    .font(.caption)
                    .foregroundStyle(context.state.distanceKm <= 1 ? .red : .secondary)
            }
            .padding()
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.destination)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(String(format: "%.1f km", context.state.distanceKm))
                        .fontWeight(.medium)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.phase)
                }
            } compactLeading: {
                Text("距家")
            } compactTrailing: {
                Text(String(format: "%.1f", context.state.distanceKm))
            } minimal: {
                Text(String(format: "%.1f", context.state.distanceKm))
            }
        }
    }
}

@main
struct BusAlarmVerifyWidgetBundle: WidgetBundle {
    var body: some Widget {
        DistanceLiveActivity()
    }
}
