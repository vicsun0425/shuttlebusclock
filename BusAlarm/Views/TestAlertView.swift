import SwiftUI
import SwiftData

/// 真机验证页：手动模拟一次「进入围栏」，用于确认声音/震动/横幅链路。
/// 上架前可从 Build Settings 里移除或隐藏此页（见 README）。
struct TestAlertView: View {
    let destinations: [Destination]

    var body: some View {
        List {
            Section {
                Text("点下面的按钮模拟一次到站提醒，确认声音、震动、锁屏横幅是否正常。真机测试请调大音量。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(destinations.filter { $0.isEnabled }) { dest in
                Button {
                    NotificationService.shared.fireArrivalAlert(
                        destinationName: dest.name,
                        distanceKm: dest.triggerRadiusMeters / 1000,
                        destinationID: dest.id
                    )
                } label: {
                    Label("模拟「到\(dest.name)」提醒", systemImage: "bell.waveform")
                }
            }
            if destinations.filter({ $0.isEnabled }).isEmpty {
                Text("没有启用的目的地，请先添加并开启一个目的地。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("测试提醒")
    }
}
