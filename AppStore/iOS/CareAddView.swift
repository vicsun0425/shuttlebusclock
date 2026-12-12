import SwiftUI
import SwiftData
import MapKit

/// 关怀模式添加向导：位置 → 名称 → 距离 → 时段，4 步，每步一张大卡片。
/// 写入与原 AddDestinationView 相同的 Destination 模型，数据完全共用。
struct CareAddView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    /// 编辑态删除确认（iOS 26 以下没有原生左滑时的删除入口）
    @State private var showDeleteConfirm = false

    var destination: Destination? = nil
    var onSave: (Destination) -> Void

    /// 初始步骤接 DebugFlags.careStep，方便冷启动直达任一步截图（仅 Debug 生效）
    @State private var step: Int = DebugFlags.careStep ?? 0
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
    @State private var pickedCoordinate: CLLocationCoordinate2D
    @State private var camera: MapCameraPosition
    @StateObject private var locationSearch = LocationSearch()
    @FocusState private var searchFocused: Bool
    /// 拖动地图后反查地址：防抖 0.6s，同一落点不重复请求
    @State private var geocodeTask: Task<Void, Never>?
    @State private var addressCoordinate: CLLocationCoordinate2D?
    /// 地图拖动时相机每帧都在变；延迟合并后再更新落点，避免逐帧重绘把地图拽回去。
    @State private var cameraTask: Task<Void, Never>?

    private let totalSteps = 4
    private var isEditing: Bool { destination != nil }

    init(destination: Destination? = nil, onSave: @escaping (Destination) -> Void) {
        self.destination = destination
        self.onSave = onSave
        _name = State(initialValue: destination?.name ?? "")
        _address = State(initialValue: destination?.address ?? "")
        _strongKm = State(initialValue: destination?.strongKm ?? 1.0)
        // 编辑态永远用真实值；新建态在 Debug 下可用 -careWindowOn 预置展开，方便排版验证。
        _windowEnabled = State(initialValue: destination?.windowEnabled ?? DebugFlags.careWindowOn)
        _windowStart = State(initialValue: destination?.windowStart ?? DestinationStore.time(7, 0))
        _windowEnd = State(initialValue: destination?.windowEnd ?? DestinationStore.time(9, 0))
        _weekdays = State(initialValue: destination?.weekdays ?? .weekdays)
        _fallbackEnabled = State(initialValue: destination?.fallbackEnabled ?? true)
        _fallbackLead = State(initialValue: destination?.fallbackLeadMinutes ?? 10)
        _repeatAlert = State(initialValue: destination?.repeatAlert ?? true)
        let center = CLLocationCoordinate2D(
            latitude: destination?.latitude ?? 31.2989,
            longitude: destination?.longitude ?? 120.5853)
        _pickedCoordinate = State(initialValue: center)
        _camera = State(initialValue: .region(MKCoordinateRegion(
            center: center, span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))))
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    stepContent
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }
                // 选位置这一步要能拖地图精调落点。外层滚动容器会抢走平移手势，
                // 因此这一步禁用 ScrollView 滚动，地图自己接管手势。
                .scrollDisabled(step == 0)
                footer
            }
        }
        .navigationTitle(isEditing ? L("care.edit") : L("home.addDestination"))
        // 系统原生控件（DatePicker / 文本光标 / 弹窗按钮）默认走 iOS 蓝，
        // 会跟 App 的琥珀主色割裂。整页统一 tint，避免「关怀页出现蓝色按钮」。
        .tint(AppTheme.accent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        // 导航栏只有标题；删除作为破坏性次要操作移到最后一步底部大按钮。
        .alert(L("common.delete"), isPresented: $showDeleteConfirm) {
            Button(L("common.delete"), role: .destructive) { deleteCurrent() }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("dest.deleteConfirm"))
        }
    }

    /// 删除当前目的地（编辑态）
    private func deleteCurrent() {
        guard let dest = destination else { return }
        DestinationDeletion.remove(dest, context: modelContext)
        dismiss()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(format: L("care.step"), step + 1, totalSteps))
                .font(CareStyle.font(CareStyle.caption, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
            ProgressView(value: Double(step + 1), total: Double(totalSteps))
                .tint(Color(AppTheme.accent))
        }
        .padding(.horizontal, 20).padding(.top, 12)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0: locationStep
        case 1: nameStep
        case 2: distanceStep
        default: windowStep
        }
    }

    // MARK: - 第 1 步：选位置
    private var locationStep: some View {
        VStack(spacing: 18) {
            CareCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("care.step.location"))
                        .font(CareStyle.font(32, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(CareStyle.font(24))
                            .foregroundStyle(AppTheme.textSecondary)
                        TextField(L("add.searchPlaceholder"), text: $locationSearch.query)
                            .font(CareStyle.font(CareStyle.body))
                            .foregroundStyle(AppTheme.textPrimary)
                            .focused($searchFocused)
                            .submitLabel(.done)
                            .onSubmit { searchFocused = false }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: CareStyle.tap)
                    .background(Color(AppTheme.card))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            if searchFocused && !locationSearch.query.isEmpty {
                CareCard {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if locationSearch.completions.isEmpty {
                                Text(L("add.searchNoResult"))
                                    .font(CareStyle.font(CareStyle.caption))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .padding(.vertical, 12)
                            } else {
                                ForEach(locationSearch.completions, id: \.self) { completion in
                                    Button {
                                        Task { await selectSuggestion(completion) }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "mappin.circle.fill")
                                                .font(CareStyle.font(24))
                                                .foregroundStyle(AppTheme.accent)
                                            Text(completion.title)
                                                .font(CareStyle.font(CareStyle.body))
                                                .foregroundStyle(AppTheme.textPrimary)
                                                .lineLimit(1).minimumScaleFactor(0.75)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                }
            }
            CareCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("add.selectedLocation"))
                        .font(CareStyle.font(CareStyle.caption, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Map(position: $camera)
                        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                        .onMapCameraChange { ctx in
                            guard !locationSearch.isResolving else { return }
                            let center = ctx.region.center
                            // 拖动中只做一次合并更新，避免每帧改 State 引起地图回弹。
                            cameraTask?.cancel()
                            cameraTask = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 250_000_000)
                                guard !Task.isCancelled else { return }
                                pickedCoordinate = center
                                resolveAddress(for: center)
                            }
                        }
                        .frame(height: 220)
                        // 中心 pin 明确告诉用户「地图中心就是落点」，否则拖了也不知道选没选中。
                        .overlay(alignment: .center) {
                            Image(systemName: "mappin.circle.fill")
                                .font(CareStyle.font(38))
                                .foregroundStyle(AppTheme.accent)
                                .shadow(radius: 4)
                                .offset(y: -14)
                                .allowsHitTesting(false)
                        }
                        .overlay(alignment: .bottom) {
                            HStack(spacing: 6) {
                                Image(systemName: "hand.draw.fill")
                                Text(L("add.dragMap"))
                            }
                            .font(CareStyle.font(14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.black.opacity(0.55))
                            .clipShape(Capsule())
                            .padding(.bottom, 10)
                            .allowsHitTesting(false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text(address.isEmpty ? L("add.address.resolving") : address)
                        .font(CareStyle.font(CareStyle.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                    Text(String(format: "%.5f, %.5f",
                                pickedCoordinate.latitude, pickedCoordinate.longitude))
                        .font(CareStyle.font(14))
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }
        }
    }

    // MARK: - 第 2 步：起名字
    private var nameStep: some View {
        CareCard {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("care.step.name"))
                    .font(CareStyle.font(32, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                TextField(L("add.namePlaceholder"), text: $name)
                    .font(CareStyle.font(34, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 84)
                    .background(Color(AppTheme.card))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AppTheme.cardStroke, lineWidth: 1))
                // 起名字：默认留空，下面三个大按钮一点就填，不用删长地址。
                let quickNames: [(String, String)] = [
                    (L("care.quick.home"), "house.fill"),
                    (L("care.quick.work"), "building.2.fill"),
                    (L("care.quick.school"), "graduationcap.fill")
                ]
                HStack(spacing: 10) {
                    ForEach(quickNames.indices, id: \.self) { i in
                        let title = quickNames[i].0
                        let on = name == title
                        Button { name = title } label: {
                            HStack(spacing: 6) {
                                Image(systemName: quickNames[i].1)
                                Text(title)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .font(CareStyle.font(20, weight: .semibold))
                            .foregroundStyle(on ? AppTheme.onStatus : AppTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(on ? Color(AppTheme.success) : Color(AppTheme.card))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(on ? Color.clear : AppTheme.cardStroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("care.quick.\(i)")
                    }
                }
            }
        }
    }

    // MARK: - 第 3 步：多远提醒 + 提醒方式（大按钮点选，不用滑杆）
    private var distanceStep: some View {
        VStack(spacing: 18) {
            CareCard {
                VStack(alignment: .leading, spacing: 18) {
                    Text(L("care.step.distance"))
                        .font(CareStyle.font(32, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(L("care.pickDistance"))
                        .font(CareStyle.font(CareStyle.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach([0.5, 1.0, 2.0, 3.0, 5.0], id: \.self) { km in
                            Button {
                                strongKm = km
                            } label: {
                                Text(String(format: "%.1f km", km))
                                    .font(CareStyle.font(28, weight: .bold))
                                    .foregroundStyle(strongKm == km ? AppTheme.onStatus : AppTheme.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: CareStyle.tap)
                                    .background(strongKm == km ? Color(AppTheme.success) : Color(AppTheme.card))
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(strongKm == km ? Color.clear : AppTheme.cardStroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            // 提醒方式：关怀模式也用超大按钮二选一，说明文字随选择切换
            CareCard {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L("add.alertMode"))
                        .font(CareStyle.font(30, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    ForEach([false, true], id: \.self) { isEach in
                        let on = repeatAlert == isEach
                        Button {
                            repeatAlert = isEach
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isEach ? "repeat" : "1.circle")
                                    .font(CareStyle.font(26, weight: .semibold))
                                Text(L(isEach ? "add.alertMode.each" : "add.alertMode.once"))
                                    .font(CareStyle.font(CareStyle.body, weight: .bold))
                                Spacer(minLength: 0)
                                if on {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(CareStyle.font(26, weight: .semibold))
                                }
                            }
                            .foregroundStyle(on ? AppTheme.onStatus : AppTheme.textPrimary)
                            .padding(.horizontal, 22)
                            .frame(maxWidth: .infinity, minHeight: CareStyle.tap)
                            .background(on ? Color(AppTheme.success) : Color(AppTheme.card))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(on ? Color.clear : AppTheme.cardStroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L(isEach ? "add.alertMode.each" : "add.alertMode.once"))
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                        .accessibilityIdentifier(isEach ? "care.alertMode.each" : "care.alertMode.once")
                    }
                    Text(L(repeatAlert ? "add.alertMode.each.desc" : "add.alertMode.once.desc"))
                        .font(CareStyle.font(CareStyle.caption))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 状态文案里的时间段，跟随系统 locale（日文/韩文不会露出中文时间格式）。
    private var windowTimeText: String {
        let start = windowStart.formatted(date: .omitted, time: .shortened)
        let end = windowEnd.formatted(date: .omitted, time: .shortened)
        return "\(start)–\(end)"
    }

    // MARK: - 第 4 步：什么时段
    private var windowStep: some View {
        VStack(spacing: 18) {
            CareCard {
                VStack(alignment: .leading, spacing: 18) {
                    Text(L("care.step.window"))
                        .font(CareStyle.font(32, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    // 标题和说明分成两行：说明字号跟正文走（19pt），不能用 16pt 小字，
                    // 否则关怀模式下「一般人不理解这一步要干嘛」。
                    Text(L("care.window.hint"))
                        .font(CareStyle.font(19))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // 开关下方直接写「现在会怎样」，长辈不必推断开关含义。
                    CareToggleRow(
                        title: L("care.onlyWindow"),
                        isOn: windowEnabled,
                        statusText: windowEnabled
                            ? L("care.window.effectOn", windowTimeText)
                            : L("care.window.effectOff")
                    ) {
                        windowEnabled.toggle()
                    }
                    if windowEnabled {
                        // 两行独立时间选择：原来的 HStack 在关怀模式 22pt 大字下
                        // 会超出屏幕宽度（两个 DatePicker + 「to」挤在一行）。
                        VStack(alignment: .leading, spacing: 12) {
                            timeRow(title: L("add.start"), selection: $windowStart)
                            timeRow(title: L("add.end"), selection: $windowEnd)
                        }
                    }
                }
            }
            if windowEnabled {
                CareCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L("care.repeatDays"))
                            .font(CareStyle.font(CareStyle.body, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        // 7 个固定 56pt 圆 = 392pt + 间距 48pt = 440pt，
                        // 已经等于整机宽度，再算卡片内边距就会把整页撑出屏幕
                        // （标题贴左边、底部按钮右侧被裁）。改成按可用宽度自适应。
                        GeometryReader { geo in
                            let side = min(56, (geo.size.width - 6 * 6) / 7)
                            HStack(spacing: 6) {
                                ForEach(1...7, id: \.self) { w in
                                    let on = weekdays.contains(w)
                                    let label = WeekdaySchedule.label(w)
                                    Button { weekdays.toggle(w) } label: {
                                        Text(label)
                                            // 日/韩/中是单字，22pt 正好；英文是 Mon/Tue/Wed 三字母，
                                            // 22pt 会撑破自适应圆钮（表现为 "W..." 被截断、字母贴边）。
                                            // 按字符数降字号 + 允许再缩，四语都不溢出。
                                            .font(CareStyle.font(label.count > 1 ? 17 : 22,
                                                                 weight: .bold))
                                            .minimumScaleFactor(0.6)
                                            .lineLimit(1)
                                            .foregroundStyle(on
                                                ? AppTheme.onStatus
                                                : AppTheme.textPrimary)
                                            .frame(width: side, height: side)
                                            // 未选中也不能和卡片同色，否则「六 / 日」看起来只是两个字。
                                            .background(on
                                                ? Color(AppTheme.accent)
                                                : AppTheme.textSecondary.opacity(0.14))
                                            .clipShape(Circle())
                                            .overlay(Circle().stroke(
                                                on ? Color.clear : AppTheme.cardStroke,
                                                lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(height: 56)
                    }
                }
            }
            CareCard {
                CareToggleRow(title: L("add.fallback"), isOn: fallbackEnabled) {
                    fallbackEnabled.toggle()
                }
            }
        }
    }

    /// 单行时间选择：左侧固定标签，右侧 DatePicker 自适应宽度，
    /// 并显式 tint 成琥珀色，去掉系统默认的蓝色时间按钮。
    @ViewBuilder
    private func timeRow(title: String, selection: Binding<Date>) -> some View {
        HStack(spacing: 14) {
            Text(title)
                .font(CareStyle.font(CareStyle.body, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(width: 76, alignment: .leading)
            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(AppTheme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: CareStyle.tap)
                // 给时间选择区一块明确的底 + 描边，让「这里能点」一眼可见，
                // 而不是一行灰色小字糊在白卡片上。
                .background(AppTheme.textSecondary.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
        }
    }

    // MARK: - 底部导航
    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                if step > 0 {
                    CareButton(L("care.back"), systemImage: "chevron.left") {
                        withAnimation { step -= 1 }
                    }
                }
                CareButton(step == totalSteps - 1
                           ? (isEditing ? L("add.saveEdit") : L("add.save"))
                           : L("care.next"),
                           systemImage: step == totalSteps - 1 ? "checkmark.circle.fill" : "chevron.right",
                           filled: true,
                           identifier: step == totalSteps - 1 ? "care.add.saveButton" : "care.add.nextButton") {
                    if step == totalSteps - 1 {
                        save()
                    } else {
                        withAnimation { step += 1 }
                    }
                }
            }
            // 删除只在编辑态最后一步出现，和「保存修改」上下分区，不并列
            if isEditing && step == totalSteps - 1 {
                Button { showDeleteConfirm = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trash")
                        Text(L("dest.deleteButton"))
                    }
                    .font(CareStyle.font(22, weight: .bold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(Color.red.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.red.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("care.add.deleteButton")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func selectSuggestion(_ completion: MKLocalSearchCompletion) async {
        locationSearch.isResolving = true
        defer { locationSearch.isResolving = false }
        guard let placemark = await locationSearch.resolve(completion),
              let coord = placemark.location?.coordinate else { return }
        pickedCoordinate = coord
        // 名称保持为空：联想结果往往是整条英文地址，自动带出来很难删。
        // 让用户在下一步用「家 / 公司 / 学校」或自己输入，名字短、卡片才不溢出。
        address = Self.formatAddress(placemark)
        addressCoordinate = coord
        geocodeTask?.cancel()
        locationSearch.query = completion.title
        withAnimation(.easeInOut(duration: 0.35)) {
            camera = .region(MKCoordinateRegion(
                center: coord, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
        }
        searchFocused = false
    }

    private static func formatAddress(_ p: CLPlacemark) -> String {
        var seen = Set<String>()
        return [p.name, p.subLocality, p.locality, p.administrativeArea, p.country]
            .compactMap { $0 }.filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
            .joined(separator: " ")
    }

    /// 拖动地图后反查地址：防抖 0.6s，同一落点约 50m 内不重复请求。
    private func resolveAddress(for coord: CLLocationCoordinate2D) {
        if let known = addressCoordinate, Self.samePlace(known, coord) { return }
        geocodeTask?.cancel()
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
            }
        }
    }

    private static func samePlace(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) < 0.0005 && abs(a.longitude - b.longitude) < 0.0005
    }

    private func save() {
        let resolvedName = name.isEmpty ? L("add.unnamed") : name
        let resolvedAddress = address.isEmpty
            ? String(format: "%.5f, %.5f", pickedCoordinate.latitude, pickedCoordinate.longitude)
            : address
        if let existing = destination {
            // 编辑态：**直接改原来的托管对象**，@Model 引用被 modelContext 跟踪，
            // 调用方 onSave 只负责 save()。构造同 id 新对象再丢弃会导致所有字段
            //（含 repeatAlert 提醒方式）都不写回 —— 正是「改了却记不住」的根因。
            // symbol/tintIndex/isEnabled 向导未暴露，保留原值不动。
            existing.name = resolvedName
            existing.address = resolvedAddress
            existing.latitude = pickedCoordinate.latitude
            existing.longitude = pickedCoordinate.longitude
            existing.strongKm = strongKm
            existing.windowEnabled = windowEnabled
            existing.windowStart = windowStart
            existing.windowEnd = windowEnd
            existing.weekdays = weekdays
            existing.fallbackEnabled = fallbackEnabled
            existing.fallbackLeadMinutes = fallbackLead
            existing.repeatAlert = repeatAlert
            onSave(existing)
        } else {
            let dest = Destination(
                name: resolvedName,
                address: resolvedAddress,
                latitude: pickedCoordinate.latitude, longitude: pickedCoordinate.longitude,
                mode: .once, strongKm: strongKm,
                windowEnabled: windowEnabled, windowStart: windowStart, windowEnd: windowEnd,
                weekdays: weekdays, fallbackEnabled: fallbackEnabled,
                fallbackLeadMinutes: fallbackLead, repeatAlert: repeatAlert)
            onSave(dest)
        }
        dismiss()
    }
}
