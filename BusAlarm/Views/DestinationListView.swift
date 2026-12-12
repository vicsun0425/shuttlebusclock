import SwiftUI
import SwiftData

/// 主页面：目的地列表 + 权限状态 + 添加入口
struct DestinationListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Destination.createdAt, order: .reverse) private var destinations: [Destination]

    @StateObject private var location = LocationService.shared
    @StateObject private var notifications = NotificationService.shared
    @State private var showAddSheet = false
    @State private var editingDestination: Destination?
    @State private var showPermissionAlert = false

    var body: some View {
        NavigationStack {
            List {
                permissionSection

                if destinations.isEmpty {
                    emptySection
                } else {
                    destinationSection
                }

                infoSection
            }
            .navigationTitle("班车闹钟")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddDestinationView { name, coordinate, radius, weekdays in
                    let dest = Destination(
                        name: name,
                        latitude: coordinate.latitude,
                        longitude: coordinate.longitude,
                        triggerRadiusMeters: radius,
                        repeatWeekdays: weekdays
                    )
                    modelContext.insert(dest)
                    try? modelContext.save()
                    location.syncRegions(with: destinations + [dest])
                }
            }
            .sheet(item: $editingDestination) { dest in
                EditDestinationView(destination: dest)
            }
            .alert("需要「始终」定位权限", isPresented: $showPermissionAlert) {
                Button("去设置") { location.openSettings() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("锁屏乘车时仍需定位才能在接近家时提醒你。请在设置中选「始终」并打开「精确位置」。")
            }
            .onAppear {
                location.syncRegions(with: destinations)
                Task {
                    await notifications.requestAuthorization()
                    await notifications.refreshAuthorizationStatus()
                }
            }
            .onChange(of: destinations.map { "\($0.id.uuidString)-\($0.isEnabled)-\($0.triggerRadiusMeters)-\($0.repeatWeekdays)" }) { _, _ in
                location.syncRegions(with: destinations)
            }
        }
    }

    // MARK: - Sections

    private var permissionSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: location.needsAlwaysPermission ? "location.slash.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(location.needsAlwaysPermission ? .orange : .green)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(location.locationPermissionDescription)
                        .font(.subheadline.bold())
                    Text("通知：\(notifications.authorizationGranted ? "已开启 ✅" : "未开启，去设置里打开")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if location.needsAlwaysPermission {
                Button("开启后台定位") {
                    if location.authorizationStatus == .notDetermined {
                        location.requestWhenInUseAuthorization()
                    } else {
                        showPermissionAlert = true
                    }
                }
            }
        } header: {
            Text("运行状态")
        }
    }

    private var emptySection: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "house.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(.blue)
                Text("还没有目的地")
                    .font(.headline)
                Text("点右上角 ＋ 添加「家」，设好提醒距离，上车后不用再盯手机。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
    }

    private var destinationSection: some View {
        Section {
            ForEach(destinations) { dest in
                NavigationLink(value: dest.id) {
                    DestinationRow(destination: dest)
                        .contextMenu {
                            Button("编辑") { editingDestination = dest }
                            Button(role: .destructive) {
                                modelContext.delete(dest)
                                try? modelContext.save()
                                location.syncRegions(with: destinations.filter { $0.id != dest.id })
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        modelContext.delete(dest)
                        try? modelContext.save()
                        location.syncRegions(with: destinations.filter { $0.id != dest.id })
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
            .onMove { from, to in
                // 列表顺序不影响功能，仅作视觉调整
            }
        } header: {
            Text("我的目的地")
        } footer: {
            Text("地理围栏只在「从外进入」时响一次。停在圈内不会反复提醒，需要离开后再进入。")
        }
        .navigationDestination(for: UUID.self) { id in
            if let dest = destinations.first(where: { $0.id == id }) {
                EditDestinationView(destination: dest)
            }
        }
    }

    private var infoSection: some View {
        Section {
            NavigationLink {
                TestAlertView(destinations: destinations)
            } label: {
                Label("测试提醒（真机验证）", systemImage: "bell.badge.waveform")
            }
        } header: {
            Text("调试")
        } footer: {
            Text("所有位置数据只存在这台手机上，不上传任何服务器。")
        }
    }
}

/// 目的地行
private struct DestinationRow: View {
    let destination: Destination

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: destination.isEnabled ? "bell.circle.fill" : "bell.slash.circle")
                .foregroundStyle(destination.isEnabled ? .blue : .gray)
                .font(.title2)
            VStack(alignment: .leading, spacing: 3) {
                Text(destination.name)
                    .font(.headline)
                Text("距 \(String(format: "%.1f", destination.triggerRadiusMeters / 1000)) 公里时提醒 · \(weekdayText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !destination.isEnabled {
                Text("已关闭")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var weekdayText: String {
        let all = (destination.repeatWeekdays & 0b1111111) == 0b1111111
        if all { return "每天" }
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return names.enumerated()
            .filter { destination.repeatWeekdays & (1 << $0.offset) != 0 }
            .map { "周\($0.element)" }
            .joined(separator: "、")
    }
}
