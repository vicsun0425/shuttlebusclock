import SwiftUI
import MapKit

struct AddDestinationView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: DestinationStore

    var destination: Destination? = nil
    var onSave: (Destination) -> Void

    @State private var name: String
    @State private var address: String
    @State private var mode: AlertMode
    @State private var weakKm: Double
    @State private var strongKm: Double
    @State private var windowEnabled: Bool
    @State private var windowStart: Date
    @State private var windowEnd: Date
    @State private var weekdays: WeekdaySchedule
    @State private var fallbackEnabled: Bool
    @State private var fallbackLead: Int
    @State private var symbol: String
    @State private var tintIndex: Int
    @State private var camera = MapCameraPosition.region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 31.2989, longitude: 120.5853),
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)))

    private let icons = ["house.fill", "building.2.fill", "graduationcap.fill",
                         "figure.walk", "tram.fill", "airplane"]
    private var isEditing: Bool { destination != nil }

    init(destination: Destination? = nil, onSave: @escaping (Destination) -> Void) {
        self.destination = destination
        self.onSave = onSave
        _name = State(initialValue: destination?.name ?? "")
        _address = State(initialValue: destination?.address ?? "")
        _mode = State(initialValue: destination?.mode ?? .strongOnly)
        _weakKm = State(initialValue: destination?.weakKm ?? 3.0)
        _strongKm = State(initialValue: destination?.strongKm ?? 1.0)
        let w = destination?.window ?? CommuteWindow(
            enabled: true,
            start: DestinationStore.time(7, 0),
            end: DestinationStore.time(9, 0))
        _windowEnabled = State(initialValue: w.enabled)
        _windowStart = State(initialValue: w.start)
        _windowEnd = State(initialValue: w.end)
        _weekdays = State(initialValue: w.weekdays)
        _fallbackEnabled = State(initialValue: w.fallbackEnabled)
        _fallbackLead = State(initialValue: w.fallbackLeadMinutes)
        _symbol = State(initialValue: destination?.symbol ?? "house.fill")
        _tintIndex = State(initialValue: destination?.tintIndex ?? 0)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    mapCard
                    nameCard
                    iconCard
                    modeCard
                    distanceCard
                    scheduleCard
                    saveButton
                }
                .padding(20)
            }
        }
        .navigationTitle(isEditing ? "编辑目的地" : "添加目的地")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }.foregroundStyle(AppTheme.textSecondary)
            }
        }
    }

    // MARK: 地图选点
    private var mapCard: some View {
        ZStack(alignment: .bottom) {
            Map(position: $camera)
                .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                .frame(height: 220)
                .colorScheme(.dark)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            // 中心大头针
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 38))
                .foregroundStyle(AppTheme.accent)
                .shadow(radius: 4)
                .offset(y: -110)

            HStack(spacing: 6) {
                Image(systemName: "hand.draw.fill")
                Text("拖动地图选点")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.black.opacity(0.55))
            .clipShape(Capsule())
            .padding(.bottom, 12)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    // MARK: 名称
    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldLabel("名称", icon: "tag.fill")
            TextField("家 / 公司 / 学校", text: $name)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(14)
                .background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))

            fieldLabel("地址", icon: "mappin.and.ellipse")
            TextField("选填，方便识别", text: $address)
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(14)
                .background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
        }
    }

    private func fieldLabel(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AppTheme.textSecondary)
    }

    // MARK: 图标选择
    private var iconCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldLabel("图标", icon: "square.grid.2x2.fill")
            HStack(spacing: 10) {
                ForEach(icons.indices, id: \.self) { i in
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(symbol == icons[i] ? AppTheme.tint(for: i).opacity(0.24) : AppTheme.card)
                            .frame(width: 46, height: 46)
                        Image(systemName: icons[i])
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(symbol == icons[i] ? AppTheme.tint(for: i) : AppTheme.textSecondary)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(symbol == icons[i] ? AppTheme.tint(for: i) : AppTheme.cardStroke,
                                lineWidth: symbol == icons[i] ? 2 : 1))
                    .onTapGesture {
                        symbol = icons[i]; tintIndex = i
                    }
                }
            }
        }
    }

    // MARK: 提醒模式
    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldLabel("提醒模式", icon: "bell.badge.fill")
            VStack(spacing: 8) {
                ForEach(AlertMode.allCases) { m in
                    modeRow(m)
                }
            }
        }
    }

    private func modeRow(_ m: AlertMode) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(m == mode ? AppTheme.accent : AppTheme.textTertiary.opacity(0.3))
                    .frame(width: 20, height: 20)
                if m == mode {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.black)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.rawValue)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(m.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
        }
        .padding(13)
        .background(m == mode ? AppTheme.accent.opacity(0.10) : AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(m == mode ? AppTheme.accent.opacity(0.5) : AppTheme.cardStroke, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { mode = m }
    }

    // MARK: 距离
    @ViewBuilder
    private var distanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            fieldLabel("触发距离", icon: "ruler.fill")

            if mode != .strongOnly {
                sliderRow(title: "弱提醒（轻震一次）", value: $weakKm, range: 1...5,
                          step: 0.5, tint: AppTheme.info)
            }
            sliderRow(title: "强提醒（持续震动）", value: $strongKm, range: 0.3...3,
                      step: 0.1, tint: AppTheme.accent)

            // 距离示意
            distanceDiagram
        }
        .padding(16)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, step: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(String(format: "%.1f km", value.wrappedValue))
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(tint)
            }
            Slider(value: value, in: range, step: step)
                .tint(tint)
        }
    }

    private var distanceDiagram: some View {
        let weak = mode == .strongOnly ? 0 : weakKm
        return HStack(spacing: 0) {
            ZStack {
                Circle().fill(AppTheme.accent).frame(width: 36, height: 36)
                Image(systemName: "mappin.circle.fill").foregroundStyle(.black).font(.system(size: 20))
            }
            ZStack {
                Capsule().fill(AppTheme.info.opacity(0.5)).frame(height: 4)
                if weak > 0 {
                    Circle().fill(AppTheme.info).frame(width: 12, height: 12)
                        .offset(x: 40)
                }
            }
            ZStack {
                Capsule().fill(AppTheme.accent.opacity(0.5)).frame(height: 4)
                Circle().fill(AppTheme.accent).frame(width: 12, height: 12)
                    .offset(x: 20)
            }
            Text("目的地").font(.system(size: 11)).foregroundStyle(AppTheme.textTertiary)
                .padding(.leading, 6)
        }
        .padding(.top, 4)
    }

    // MARK: 该目的地独立提醒时段
    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("提醒时段", icon: "clock.arrow.circlepath")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $windowEnabled) {
                    Text("只在设定时段提醒")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .tint(AppTheme.accent)

                if windowEnabled {
                    Divider().background(AppTheme.cardStroke)
                    HStack(spacing: 12) {
                        DatePicker("开始", selection: $windowStart, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .colorScheme(.dark)
                        Text("至").font(.system(size: 13)).foregroundStyle(AppTheme.textSecondary)
                        DatePicker("结束", selection: $windowEnd, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .colorScheme(.dark)
                    }

                    Divider().background(AppTheme.cardStroke)
                    // 星期排程
                    VStack(alignment: .leading, spacing: 8) {
                        Text("重复").font(.system(size: 12)).foregroundStyle(AppTheme.textSecondary)
                        HStack(spacing: 6) {
                            ForEach(1...7, id: \.self) { w in
                                let on = weekdays.contains(w)
                                Text(WeekdaySchedule.labels[w - 1])
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(on ? .black : AppTheme.textSecondary)
                                    .frame(width: 30, height: 30)
                                    .background(on ? AppTheme.accent : AppTheme.card)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(on ? AppTheme.accent : AppTheme.cardStroke, lineWidth: 1))
                                    .onTapGesture { weekdays.toggle(w) }
                            }
                        }
                        Text(weekdays.shortText)
                            .font(.system(size: 11)).foregroundStyle(AppTheme.textTertiary)
                    }

                    Divider().background(AppTheme.cardStroke)
                    // 时间兜底
                    Toggle(isOn: $fallbackEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("时间兜底").font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("地铁无信号时，到点也提醒一次")
                                .font(.system(size: 11)).foregroundStyle(AppTheme.textSecondary)
                        }
                    }.tint(AppTheme.accent)

                    if fallbackEnabled {
                        HStack {
                            Text("提前").font(.system(size: 12)).foregroundStyle(AppTheme.textSecondary)
                            Picker("", selection: $fallbackLead) {
                                ForEach([5, 10, 15, 20, 30], id: \.self) { m in
                                    Text("\(m) 分钟").tag(m)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(AppTheme.accent)
                            Text("提醒").font(.system(size: 12)).foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            }
            .padding(14)
            .background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1))
        }
    }

    // MARK: 保存
    private var saveButton: some View {
        Button {
            let dest = Destination(
                id: destination?.id ?? UUID(),
                name: name.isEmpty ? "未命名" : name,
                address: address, symbol: symbol, tintIndex: tintIndex,
                isEnabled: destination?.isEnabled ?? true,
                mode: mode, weakKm: weakKm, strongKm: strongKm,
                window: CommuteWindow(enabled: windowEnabled,
                                      start: windowStart, end: windowEnd,
                                      weekdays: weekdays,
                                      fallbackEnabled: fallbackEnabled,
                                      fallbackLeadMinutes: fallbackLead))
            onSave(dest)
            dismiss()
        } label: {
            Text(isEditing ? "保存修改" : "添加目的地")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.top, 4)
    }
}
