import SwiftUI
import MapKit
import CoreLocation

/// 添加目的地：地图选点 + 提醒距离 + 重复日
struct AddDestinationView: View {
    let onSave: (String, CLLocationCoordinate2D, Double, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = "家"
    @State private var radiusKm: Double = 2.0
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selectedCoordinate: CLLocationCoordinate2D?
    @State private var weekdays = 0b1111111
    @State private var showLocationDenied = false

    private let locationManager = CLLocationManager()

    var body: some View {
        NavigationStack {
            Form {
                Section("目的地名称") {
                    TextField("例如：家 / 学校 / 公司", text: $name)
                }

                Section("在地图上选点") {
                    MapReader { proxy in
                        Map(position: $position)
                            .frame(height: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(alignment: .center) {
                                if let coord = selectedCoordinate {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.title)
                                        .foregroundStyle(.red)
                                        .offset(y: -12)
                                } else {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.title)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .onTapGesture { screenPoint in
                                // MapReader 把屏幕坐标转成地图坐标
                                if let coord = proxy.convert(screenPoint, from: .local) {
                                    selectedCoordinate = coord
                                }
                            }
                    }

                    if selectedCoordinate == nil {
                        Text("点一下地图，把大头针放到你家位置")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("用我当前位置") { useCurrentLocation() }
                    }
                }

                Section("提醒距离") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("距离家还有")
                            Spacer()
                            Text(String(format: "%.1f 公里", radiusKm))
                                .font(.headline)
                                .foregroundStyle(.blue)
                        }
                        Slider(value: $radiusKm, in: 0.3...5.0, step: 0.1)
                        Text("建议 1–3 公里。太小来不及准备，太大容易提前响。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("重复") {
                    WeekdayPicker(weekdays: $weekdays)
                }
            }
            .navigationTitle("添加目的地")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let coord = selectedCoordinate, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                            showLocationDenied = true
                            return
                        }
                        onSave(name, coord, radiusKm * 1000, weekdays)
                        dismiss()
                    }
                }
            }
            .alert("请先选点和填名称", isPresented: $showLocationDenied) {
                Button("好", role: .cancel) {}
            } message: {
                Text("在地图上点一下选择目的地位置，并填写名称。")
            }
            .onAppear {
                // 只在已授权时把镜头移到用户位置，不会重复弹权限框
                if locationManager.authorizationStatus == .authorizedAlways ||
                   locationManager.authorizationStatus == .authorizedWhenInUse {
                    position = .userLocation(fallback: .automatic)
                }
            }
        }
    }

    private func useCurrentLocation() {
        if let coord = locationManager.location?.coordinate {
            selectedCoordinate = coord
        }
    }
}

/// 编辑目的地（复用添加页需要一个带初值的版本）
struct EditDestinationView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var destination: Destination

    @State private var name: String
    @State private var radiusKm: Double
    @State private var weekdays: Int
    @State private var position: MapCameraPosition

    init(destination: Destination) {
        self.destination = destination
        _name = State(initialValue: destination.name)
        _radiusKm = State(initialValue: destination.triggerRadiusMeters / 1000)
        _weekdays = State(initialValue: destination.repeatWeekdays)
        _position = State(initialValue: .camera(MapCamera(
            centerCoordinate: destination.coordinate,
            distance: 3000
        )))
    }

    var body: some View {
        Form {
            Section("目的地名称") {
                TextField("名称", text: $name)
            }
            Section("提醒距离") {
                HStack {
                    Text("距离")
                    Spacer()
                    Text(String(format: "%.1f 公里", radiusKm))
                        .font(.headline)
                        .foregroundStyle(.blue)
                }
                Slider(value: $radiusKm, in: 0.3...5.0, step: 0.1)
            }
            Section("重复") {
                WeekdayPicker(weekdays: $weekdays)
            }
            Section {
                Toggle("开启提醒", isOn: $destination.isEnabled)
            }
            Section {
                Button("保存") {
                    destination.name = name
                    destination.triggerRadiusMeters = radiusKm * 1000
                    destination.repeatWeekdays = weekdays
                    try? modelContext.save()
                    LocationService.shared.syncRegions(with: [destination])
                    dismiss()
                }
            }
        }
        .navigationTitle("编辑目的地")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 周一到周日复选
struct WeekdayPicker: View {
    @Binding var weekdays: Int
    private let symbols = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<7, id: \.self) { index in
                Button {
                    if weekdays & (1 << index) != 0 {
                        weekdays &= ~(1 << index)
                    } else {
                        weekdays |= (1 << index)
                    }
                } label: {
                    Text(symbols[index])
                        .font(.caption.bold())
                        .frame(width: 30, height: 30)
                        .background(
                            Circle()
                                .fill(weekdays & (1 << index) != 0 ? Color.blue : Color.gray.opacity(0.2))
                        )
                        .foregroundStyle(weekdays & (1 << index) != 0 ? .white : .primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}
