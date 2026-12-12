import SwiftUI
import SwiftData

@main
struct BusAlarmApp: App {
    let modelContainer: ModelContainer
    @State private var activeAlert: NotificationService.ArrivalAlert?

    init() {
        do {
            let schema = Schema([Destination.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("无法创建本地数据库: \(error.localizedDescription)")
        }
    }

    var body: some Scene {
        WindowGroup {
            DestinationListView()
                .fullScreenCover(item: $activeAlert) { alert in
                    FullScreenAlarmView(
                        alert: alert,
                        onDismiss: { activeAlert = nil },
                        onSnooze: {
                            NotificationService.shared.scheduleSnooze(
                                destinationName: alert.destinationName,
                                distanceKm: alert.distanceKm,
                                destinationID: alert.destinationID
                            )
                        }
                    )
                }
                .onAppear {
                    // 把「围栏进入 → 发通知」这条链路接起来
                    LocationService.shared.onEnterDestination = { id in
                        guard let dest = Self.destination(withID: id, in: modelContainer) else { return }
                        guard dest.isEnabled, dest.isActiveToday else { return }
                        NotificationService.shared.fireArrivalAlert(
                            destinationName: dest.name,
                            distanceKm: dest.triggerRadiusMeters / 1000,
                            destinationID: dest.id
                        )
                    }
                    // 用户点通知横幅 → 弹出全屏提醒页
                    NotificationService.shared.onNotificationOpened = { alert in
                        activeAlert = alert
                    }
                }
        }
        .modelContainer(modelContainer)
    }

    /// 从 SwiftData 容器里按 id 找目的地（用独立 context，避免跨线程问题）
    private static func destination(withID id: UUID, in container: ModelContainer) -> Destination? {
        let context = ModelContext(container)
        let predicate = #Predicate<Destination> { $0.id == id }
        return try? context.fetch(FetchDescriptor(predicate: predicate)).first
    }
}
