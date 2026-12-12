import SwiftUI
import SwiftData
import MapKit

struct AddDestinationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    /// 编辑态删除确认（iOS 26 以下没有原生左滑时的删除入口）
    @State private var showDeleteConfirm = false

    var destination: Destination? = nil
    var onSave: (Destination) -> Void

    @State private var name: String
    @State private var address: String
    @State private var strongKm: Double
    @State private var windowEnabled: Bool
    @State private var windowStart: Date
    @State private var windowEnd: Date
    @State private var weekdays: WeekdaySchedule
    @State private var fallbackEnabled: Bool
    @State private var fallbackLead: Int
    /// 提醒方式：true=每次到站都提醒，false=今天只响一次
    @State private var repeatAlert: Bool
    @State private var symbol: String
    @State private var tintIndex: Int
    @State private var camera: MapCameraPosition
    @State private var pickedCoordinate: CLLocationCoordinate2D
    @StateObject private var locationSearch = LocationSearch()
    @FocusState private var searchFocused: Bool
    @FocusState private var nameFieldFocused: Bool
    /// 当前地址文字对应的坐标；只有落点变了才重新反查，避免覆盖联想结果
    @State private var addressCoordinate: CLLocationCoordinate2D?
    @State private var isResolvingAddress = false
    @State private var geocodeTask: Task<Void, Never>?

    private let icons = ["house.fill", "building.2.fill", "graduationcap.fill",
                         "figure.walk", "tram.fill", "airplane"]
    private var isEditing: Bool { destination != nil }

    init(destination: Destination? = nil, onSave: @escaping (Destination) -> Void) {
        self.destination = destination
        self.onSave = onSave
        _name = State(initialValue: destination?.name ?? "")
        _address = State(initialValue: destination?.address ?? "")
        _strongKm = State(initialValue: destination?.strongKm ?? 1.0)
        // 新建目的地时提醒时段默认**关闭**（与模型默认值保持一致）
        let enabled = destination?.windowEnabled ?? false
        _windowEnabled = State(initialValue: enabled)
        _windowStart = State(initialValue: destination?.windowStart ?? DestinationStore.time(7, 0))
        _windowEnd = State(initialValue: destination?.windowEnd ?? DestinationStore.time(9, 0))
        _weekdays = State(initialValue: destination?.weekdays ?? .weekdays)
        _fallbackEnabled = State(initialValue: destination?.fallbackEnabled ?? true)
        _fallbackLead = State(initialValue: destination?.fallbackLeadMinutes ?? 10)
        // 新目的地默认「每次到站」——符合 App 核心价值（来回坐地铁要反复提醒）
        _repeatAlert = State(initialValue: destination?.repeatAlert ?? true)
        _symbol = State(initialValue: destination?.symbol ?? "house.fill")
        _tintIndex = State(initialValue: destination?.tintIndex ?? 0)

        let initialCenter = CLLocationCoordinate2D(
            latitude: destination?.latitude ?? 31.2989,
            longitude: destination?.longitude ?? 120.5853)
        _camera = State(initialValue: .region(MKCoordinateRegion(
            center: initialCenter, span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))))
        _pickedCoordinate = State(initialValue: initialCenter)
        _addressCoordinate = State(initialValue: destination == nil ? nil : initialCenter)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    mapCard; nameCard; iconCard; distanceCard; alertModeCard; scheduleCard; saveButton
                    if isEditing { deleteButton }
                }.padding(20)
            }
        }
        .onAppear {
            // 预填搜索词时自动聚焦（仅 Debug 构建有预填值）
            if !locationSearch.query.isEmpty { searchFocused = true }
            // 新建时地图默认落点也反查一次地址，避免卡片一直显示"定位中"
            if address.isEmpty { resolveAddress(for: pickedCoordinate) }
            // 自动点选第一条联想，验证落点链路（仅 Debug 构建可用）
            if DebugFlags.autoPick {
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if let first = locationSearch.completions.first {
                        await selectSuggestion(first)
                    }
                }
            }
        }
        .onDisappear { geocodeTask?.cancel() }
        // 标题进导航栏：左上角系统返回箭头自动带「返回」读屏标签，
        // 底部不再放「取消」——两个返回入口会让读屏用户不知道该点哪个
        .navigationTitle(isEditing ? L("add.editTitle") : L("add.title"))
        .navigationBarTitleDisplayMode(.inline)
        // 导航栏背景与页面一致，避免系统给 toolbar 按钮加突兀的圆形底
        // 首页隐藏了导航栏，这里显式显示（返回箭头靠它）
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier(isEditing ? "add.page.edit" : "add.page.new")
        .toolbar {
            // 导航栏右上角只放主操作「保存」。删除是破坏性次要操作，
            // 按 HIG 不与之并列——移到页面底部独立红色按钮 + 确认弹窗。
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? L("add.saveEdit") : L("add.save")) { save() }
                    .font(A11y.font(15, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityIdentifier("add.saveButton.toolbar")
            }
        }
        .alert(L("common.delete"), isPresented: $showDeleteConfirm) {
            Button(L("common.delete"), role: .destructive) { deleteCurrent() }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("dest.deleteConfirm"))
        }
        // 读屏用户进入本页时播报页面标题
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                AccessibilityNotification.Announcement(
                    isEditing ? L("add.editTitle") : L("add.title")).post()
            }
        }
    }

    /// 删除当前目的地（编辑态）
    private func deleteCurrent() {
        guard let dest = destination else { return }
        DestinationDeletion.remove(dest, context: modelContext)
        dismiss()
    }

    /// 保存目的地并返回上一页
    private func save() {
        if let existing = destination {
            // 编辑态：**直接改原来的托管对象**。SwiftData 的 @Model 是引用类型，
            // 修改其属性即被 modelContext 跟踪；调用方的 onSave 只负责 save()。
            // ⚠️ 不能像新建那样构造一个同 id 的新对象再丢弃 —— 那样所有字段
            //（含 repeatAlert 提醒方式）都不会写回，编辑等于没保存。
            existing.name = name.isEmpty ? L("add.unnamed") : name
            existing.address = address.isEmpty ? String(format: "%.5f, %.5f",
                pickedCoordinate.latitude, pickedCoordinate.longitude) : address
            existing.latitude = pickedCoordinate.latitude
            existing.longitude = pickedCoordinate.longitude
            existing.symbol = symbol
            existing.tintIndex = tintIndex
            existing.strongKm = strongKm
            existing.windowEnabled = windowEnabled
            existing.windowStart = windowStart
            existing.windowEnd = windowEnd
            existing.weekdays = weekdays
            existing.fallbackEnabled = fallbackEnabled
            existing.fallbackLeadMinutes = fallbackLead
            existing.repeatAlert = repeatAlert
            existing.createdAt = destination?.createdAt ?? existing.createdAt
            onSave(existing)
        } else {
            let dest = Destination(
                name: name.isEmpty ? L("add.unnamed") : name,
                address: address.isEmpty ? String(format: "%.5f, %.5f",
                    pickedCoordinate.latitude, pickedCoordinate.longitude) : address,
                latitude: pickedCoordinate.latitude, longitude: pickedCoordinate.longitude,
                symbol: symbol, tintIndex: tintIndex,
                isEnabled: true,
                mode: .once, strongKm: strongKm,
                windowEnabled: windowEnabled, windowStart: windowStart, windowEnd: windowEnd,
                weekdays: weekdays, fallbackEnabled: fallbackEnabled,
                fallbackLeadMinutes: fallbackLead, repeatAlert: repeatAlert)
            onSave(dest)
        }
        dismiss()
    }

    /// 地图卡片
    ///
    /// 2026-12-02 修复「新建地点第一次进入时搜索框偶尔看不见」：
    /// 原来用 `ZStack(alignment: .bottom)` + `frame(maxHeight: .infinity, alignment: .top)`
    /// 让搜索框贴顶 —— ZStack 的 .bottom 与子视图的 .top 互相打架，
    /// Map 首帧异步渲染时布局未稳定，搜索框有时被挤下去并被外层 clipShape 裁掉。
    /// 改成每个浮层用 `.overlay(alignment:)` 明确钉死锚点，不再依赖 ZStack 对齐。
    private var mapCard: some View {
        Map(position: $camera)
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .onMapCameraChange { ctx in
                // 用户拖地图时，中心点即选点（搜索落点后这里也会同步）
                if !locationSearch.isResolving {
                    let center = ctx.region.center
                    pickedCoordinate = center
                    resolveAddress(for: center)
                }
            }
            .frame(height: 280)
            // 中心 pin：明确钉在地图中心，略微上移让视觉焦点落在落点上
            .overlay(alignment: .center) {
                if !searchFocused {
                    Image(systemName: "mappin.circle.fill")
                        .font(A11y.font(38))
                        .foregroundStyle(AppTheme.accent)
                        .shadow(radius: 4)
                        .offset(y: -20)
                        .allowsHitTesting(false)
                }
            }
            // 拖动提示：明确钉在底部
            .overlay(alignment: .bottom) {
                if !searchFocused {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.draw.fill")
                        Text(L("add.dragMap"))
                    }
                    .font(A11y.font(11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.black.opacity(0.55))
                    .clipShape(Capsule())
                    .padding(.bottom, 12)
                    .allowsHitTesting(false)
                }
            }
            // 搜索框 + 联想：明确钉在顶部，最后叠加保证在最上层
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    searchField
                    if searchFocused && !locationSearch.query.isEmpty {
                        suggestionList
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(A11y.font(15, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
            TextField(L("add.searchPlaceholder"), text: $locationSearch.query)
                .font(A11y.font(14)).foregroundStyle(AppTheme.textPrimary)
                .focused($searchFocused)
                .submitLabel(.done)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("add.searchField")
            if !locationSearch.query.isEmpty {
                Button { locationSearch.query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppTheme.textTertiary)
                        // 清除按钮也要够大，否则老人/运动障碍用户很难点中
                        .frame(width: A11y.minTapCompact, height: A11y.minTapCompact)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L("add.clearSearch"))
                .accessibilityIdentifier("add.clearSearchButton")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(AppTheme.card.opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    private var suggestionList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if locationSearch.completions.isEmpty {
                    HStack {
                        Text(L("add.searchNoResult"))
                            .font(A11y.font(13)).foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                    }
                    .padding(14)
                } else {
                    ForEach(locationSearch.completions, id: \.self) { completion in
                        Button {
                            Task { await selectSuggestion(completion) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(A11y.font(16)).foregroundStyle(AppTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(completion.title)
                                        .font(A11y.font(14, weight: .medium))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if !completion.subtitle.isEmpty {
                                        Text(completion.subtitle)
                                            .font(A11y.font(11)).foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("add.suggestion.\(completion.title)")
                    }
                }
            }
        }
        .frame(maxHeight: 180)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    /// 点选联想结果：解析坐标 → 移动地图 → 自动填名称/地址 → 收起搜索
    private func selectSuggestion(_ completion: MKLocalSearchCompletion) async {
        locationSearch.isResolving = true
        defer { locationSearch.isResolving = false }
        guard let placemark = await locationSearch.resolve(completion),
              let coord = placemark.location?.coordinate else { return }
        pickedCoordinate = coord
        withAnimation(.easeInOut(duration: 0.35)) {
            camera = .region(MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
        }
        // 名称留空时才自动填，避免覆盖用户已经写好的名字
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = completion.title }
        address = Self.formatAddress(placemark)
        addressCoordinate = coord   // 已用联想的真实地址，无需再反查
        geocodeTask?.cancel()
        isResolvingAddress = false
        searchFocused = false
        locationSearch.query = completion.title
    }

    /// 拖动地图后反查真实地址：防抖 0.6s，且同一坐标不重复请求。
    private func resolveAddress(for coord: CLLocationCoordinate2D) {
        if let known = addressCoordinate, Self.samePlace(known, coord) { return }
        geocodeTask?.cancel()
        isResolvingAddress = true
        geocodeTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(
                CLLocation(latitude: coord.latitude, longitude: coord.longitude)).first
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if let placemark {
                    address = Self.formatAddress(placemark)
                    addressCoordinate = coord
                }
                isResolvingAddress = false
            }
        }
    }

    /// 把 CLPlacemark 拼成一行可读地址，按「名称 → 区县 → 城市 → 省 → 国家」去重。
    private static func formatAddress(_ p: CLPlacemark) -> String {
        var seen = Set<String>()
        return [p.name, p.subLocality, p.locality, p.administrativeArea, p.country]
            .compactMap { $0 }.filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
            .joined(separator: " ")
    }

    /// 坐标近似相等判断（约 50 米内视为同一落点，避免拖动抖动反复反查）
    private static func samePlace(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) < 0.0005 && abs(a.longitude - b.longitude) < 0.0005
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldLabel(L("add.name"), icon: "tag.fill")
            TextField(L("add.namePlaceholder"), text: $name)
                .font(A11y.font(16, weight: .medium)).foregroundStyle(AppTheme.textPrimary)
                .focused($nameFieldFocused)
                .submitLabel(.done)
                .onSubmit { nameFieldFocused = false }
                .accessibilityIdentifier("add.nameField")
                .padding(14).background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
            addressCard
        }
    }

    /// 只读位置卡片：地址始终反映地图落点，不再是可随意填写的假输入框。
    private var addressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel(L("add.selectedLocation"), icon: "mappin.and.ellipse")
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isResolvingAddress ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                    .font(A11y.font(15))
                    .foregroundStyle(isResolvingAddress ? AppTheme.textTertiary : AppTheme.success)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 4) {
                    Text(address.isEmpty ? L("add.address.resolving") : address)
                        .font(A11y.font(14, weight: .medium))
                        .foregroundStyle(address.isEmpty ? AppTheme.textSecondary : AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(String(format: "%.5f, %.5f",
                                pickedCoordinate.latitude, pickedCoordinate.longitude))
                        .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(14).background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1))
            Text(L("add.address.hint"))
                .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("add.addressCard")
    }

    private func fieldLabel(_ key: String, icon: String) -> some View {
        Label(L(key), systemImage: icon)
            .font(A11y.font(13, weight: .semibold)).foregroundStyle(AppTheme.textSecondary)
    }

    private var iconCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            fieldLabel(L("add.icon"), icon: "square.grid.2x2.fill")
            HStack(spacing: 10) {
                ForEach(icons.indices, id: \.self) { i in
                    Button {
                        symbol = icons[i]; tintIndex = i
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(symbol == icons[i] ? AppTheme.tint(for: i).opacity(0.24) : AppTheme.card)
                                .frame(width: 46, height: 46)
                            Image(systemName: icons[i]).font(A11y.font(19, weight: .semibold))
                                .foregroundStyle(symbol == icons[i] ? AppTheme.tint(for: i) : AppTheme.textSecondary)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(symbol == icons[i] ? AppTheme.tint(for: i) : AppTheme.cardStroke,
                                    lineWidth: symbol == icons[i] ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: A11y.minTapCompact, minHeight: A11y.minTapCompact)
                    .contentShape(Rectangle())
                    .accessibilityLabel(L("add.icon"))
                    .accessibilityAddTraits(symbol == icons[i] ? [.isSelected] : [])
                    .accessibilityIdentifier("add.icon.\(i)")
                }
            }
        }
    }

    private var distanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel(L("add.triggerDistance"), icon: "ruler.fill")
            // 只提醒一次：用公里数控制提醒时机，想早点知道就把距离调大（例如 3km）
            sliderRow(title: "add.alertDistance", value: $strongKm,
                      range: 0.3...5, step: 0.1, tint: AppTheme.accent)
            HStack(spacing: 6) {
                Image(systemName: "info.circle").font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                Text(L("add.alertDistance.hint")).font(A11y.font(11))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    /// 提醒方式：单次提醒 / 每次到站
    ///
    /// SwiftUI 这里用两个并排大按钮而不是 Picker：
    /// 1. 每项要带一行说明，Picker 塞不下；
    /// 2. 大字/关怀模式下按钮点击区能直接复用 `A11y.minTap`。
    /// 选中态用 accent 填充 + `.isSelected` 读屏特征。
    private var alertModeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel(L("add.alertMode"), icon: "bell.badge.fill")
            HStack(spacing: 10) {
                ForEach([false, true], id: \.self) { isEach in
                    Button {
                        repeatAlert = isEach
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: isEach ? "repeat" : "1.circle")
                                .font(A11y.font(18, weight: .semibold))
                            Text(L(isEach ? "add.alertMode.each" : "add.alertMode.once"))
                                .font(A11y.font(14, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: A11y.minTap)
                        .foregroundStyle(repeatAlert == isEach
                                         ? AppTheme.onAccentButton : AppTheme.textSecondary)
                        .background(repeatAlert == isEach ? AppTheme.accent : AppTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(repeatAlert == isEach ? AppTheme.accent : AppTheme.cardStroke,
                                    lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityLabel(L(isEach ? "add.alertMode.each" : "add.alertMode.once"))
                    .accessibilityAddTraits(repeatAlert == isEach ? [.isSelected] : [])
                    .accessibilityIdentifier(isEach ? "add.alertMode.each" : "add.alertMode.once")
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "info.circle").font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                Text(L(repeatAlert ? "add.alertMode.each.desc" : "add.alertMode.once.desc"))
                    .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    private func sliderRow(title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, step: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L(title)).font(A11y.font(13))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(String(format: "%.1f km", value.wrappedValue))
                    .font(A11y.font(14, weight: .bold)).foregroundStyle(tint)
            }
            Slider(value: value, in: range, step: step).tint(tint)
                .accessibilityIdentifier("add.distanceSlider")
        }
    }

    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel(L("add.timeWindow"), icon: "clock.arrow.circlepath")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $windowEnabled) {
                    Text(L("add.onlyInWindow")).font(A11y.font(14, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                }.tint(AppTheme.accent)
                .accessibilityIdentifier("add.windowToggle")
                if windowEnabled {
                    Divider().background(AppTheme.cardStroke)
                    HStack(spacing: 12) {
                        // 时间选择器跟随系统外观，不再写死深色
                        DatePicker("add.start", selection: $windowStart, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Text(L("add.to")).font(A11y.font(13)).foregroundStyle(AppTheme.textSecondary)
                        DatePicker("add.end", selection: $windowEnd, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                    Divider().background(AppTheme.cardStroke)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("add.repeat")).font(A11y.font(12)).foregroundStyle(AppTheme.textSecondary)
                        HStack(spacing: 2) {
                            ForEach(1...7, id: \.self) { w in
                                let on = weekdays.contains(w)
                                Button {
                                    weekdays.toggle(w)
                                } label: {
                                    Text(WeekdaySchedule.label(w))
                                        .font(A11y.font(12, weight: .semibold))
                                        .foregroundStyle(on ? AppTheme.onAccentButton : AppTheme.textSecondary)
                                        // 宽度自适应：英文 Mon/Tue 比中文「一」宽，
                                        // 固定宽度会被挤掉字
                                        .frame(minWidth: A11y.minTapCompact,
                                               minHeight: A11y.minTapCompact)
                                        .padding(.horizontal, 2)
                                        .background(on ? AppTheme.accent : AppTheme.card)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(on ? AppTheme.accent : AppTheme.cardStroke, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(WeekdaySchedule.label(w))
                                .accessibilityValue(on ? L("common.on") : L("common.off"))
                                .accessibilityAddTraits(on ? [.isSelected] : [])
                                .accessibilityIdentifier("add.weekday.\(w)")
                            }
                        }
                        Text(weekdays.shortText).font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                    }
                }
                // ⚠️ 兜底开关必须**始终可见**（不能藏在 `if windowEnabled` 里）：
                // 时段默认关闭后，藏起来等于这个功能在默认状态下根本找不到。
                // 但兜底的排程时间依赖时段结束时间（windowEnd − 提前量），
                // 所以时段关闭时要把依赖关系说清楚。
                Divider().background(AppTheme.cardStroke)
                Toggle(isOn: $fallbackEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("add.fallback")).font(A11y.font(14, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(windowEnabled ? L("add.fallback.desc") : L("add.fallback.needWindow"))
                            .font(A11y.font(11))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }.tint(AppTheme.accent)
                .accessibilityIdentifier("add.fallbackToggle")
                .disabled(!windowEnabled)
                if fallbackEnabled && windowEnabled {
                    HStack {
                        Text(L("add.minutesEarlier")).font(A11y.font(12))
                            .foregroundStyle(AppTheme.textSecondary)
                        Picker("", selection: $fallbackLead) {
                            ForEach([5, 10, 15, 20, 30], id: \.self) { m in
                                Text("\(m) \(L("add.minutes"))").tag(m)
                            }
                        }.pickerStyle(.menu).tint(AppTheme.accent)
                        Spacer()
                    }
                    // 直接告诉用户「实际会在几点响」，不用自己拿结束时间减提前量
                    HStack(spacing: 6) {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 11)).foregroundStyle(AppTheme.info)
                        Text(String(format: L("add.fallback.willFireAt"),
                                   fallbackFireTimeText))
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
            .padding(14).background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1))
        }
    }

    /// 兜底通知实际触发时刻 = 提醒时段结束时间 − 提前量（跨零点自动回绕）
    private var fallbackFireTimeText: String {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: windowEnd)
        let endMin = (c.hour ?? 9) * 60 + (c.minute ?? 0)
        let fire = ((endMin - fallbackLead) % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", fire / 60, fire % 60)
    }

    private var saveButton: some View {
        Button {
            save()
        } label: {
            Text(isEditing ? L("add.saveEdit") : L("add.save"))
                .font(A11y.font(16, weight: .bold)).foregroundStyle(AppTheme.onAccentButton)
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .background(AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityIdentifier("add.saveButton")
        .padding(.top, 4)
    }

    /// 编辑态的删除入口：放在页面最底部、保存按钮下方。
    /// 破坏性操作与主操作分区，避免和保存挤在导航栏同一行造成误触。
    private var deleteButton: some View {
        Button { showDeleteConfirm = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                Text(L("dest.deleteButton"))
            }
            .font(A11y.font(15, weight: .semibold))
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(Color.red.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.red.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("add.deleteButton")
    }
}
