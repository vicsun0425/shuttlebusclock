import SwiftUI
import SwiftData

/// 全 App 的页面路由
enum AppRoute: Hashable {
    case settings
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Destination.createdAt, order: .reverse) private var destinations: [Destination]
    @EnvironmentObject private var settings: AppSettings
    @State private var showAdd = DebugFlags.showAdd
    @State private var editing: Destination? = nil
    /// 左滑删除的确认对象（nil = 不弹确认框）
    @State private var deleteTarget: Destination? = nil
    /// 当前展示的柴犬状态。真实版应跟随行程状态推导；
    /// 现在先用它做手动切换，便于逐个验收各状态素材。
    @State private var mascotState: MascotState = DebugFlags.mascotState ?? .riding
    /// 用户是否手动切换过状态（手动优先于自动推导）
    @State private var manuallyOverridden = DebugFlags.mascotState != nil

    /// 由行程协调器推导出的真实状态（无地址 → 待命中）
    @ObservedObject private var trip = TripCoordinator.shared

    /// 由 ContentView 的 NavigationStack 持有，齿轮按钮往里 push 设置页
    @Binding var path: [AppRoute]

    private var activeCount: Int { destinations.filter { $0.isEnabled }.count }

    /// 实际显示的状态
    ///
    /// 用户手动点过切换器就以手动为准（那是开发验收用的）；
    /// 否则用协调器按「目的地 + 定位 + 围栏事件」推导出的真实状态：
    /// 没有已启用的目的地 → 待命中。
    private var displayState: MascotState {
        manuallyOverridden ? mascotState : trip.state
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    mascotHero
                    // 状态切换器只在 Debug 构建显示：它是给开发逐个验收
                    // 四种状态素材用的，正式版给用户看四个状态按钮不合理。
                    #if DEBUG
                    stateSwitcher
                    #endif
                    destinationSection
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
            }
        }
        // 齿轮不用 toolbar：iOS 26 的 toolbar 按钮自带液态玻璃圆形容器，
        // 浅色模式下是个突兀的大白圆（用户反馈过）。
        // 改成页面内自绘的圆形按钮，样式完全可控，深浅两套都协调。
        // 首页导航栏整体隐藏（标题和齿轮都在页面里画），
        // push 出来的页面显式显示导航栏（那里要靠它显示返回箭头）。
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .background(AppTheme.bgTop)
        }
        // 添加/编辑是独立页面（push），左上角有返回箭头回到首页
        .navigationDestination(isPresented: $showAdd) {
            AddDestinationView { dest in modelContext.insert(dest) }
                .environmentObject(settings)
        }
        .navigationDestination(item: $editing) { dest in
            AddDestinationView(destination: dest) { _ in try? modelContext.save() }
                .environmentObject(settings)
        }
        // 左滑删除必须确认：删除是不可逆的，误触代价高
        .alert(L("common.delete"), isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button(L("common.delete"), role: .destructive) {
                if let target = deleteTarget {
                    DestinationDeletion.remove(target, context: modelContext)
                }
                deleteTarget = nil
            }
            Button(L("common.cancel"), role: .cancel) { deleteTarget = nil }
        } message: {
            Text(L("dest.deleteConfirm"))
        }
    }

    /// 右上角齿轮按钮：进入设置
    ///
    /// 自己画，不依赖系统 toolbar 材质：
    /// - iOS 26 的 toolbar 按钮自带液态玻璃圆形容器，浅色下是突兀的大白圆
    /// - 浅灰底上的白圆按钮几乎看不出边界（对比度仅 1.10:1）
    ///
    /// 改用品牌琥珀实心圆 + 深色图标：深浅两套外观下都醒目、边界清晰，
    /// 且与主视觉卡片同一套配色，视觉统一。
    private var settingsButton: some View {
        Button { path.append(.settings) } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 19, weight: .bold))
                // onAccentButton：浅色模式底是深琥珀→白字（5.21:1），
                // 深色模式底是亮琥珀→深字（10.13:1）
                .foregroundStyle(AppTheme.onAccentButton)
                .frame(width: A11y.minTap, height: A11y.minTap)
                .background(AppTheme.accent)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("settings.title"))
        .accessibilityHint(L("settings.openHint"))
        .accessibilityIdentifier("home.settingsButton")
    }

    /// 页面头部：标题 + 副标题 + 右上角齿轮
    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("home.title")).font(A11y.font(28, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(L("home.subtitle")).font(A11y.font(15)).foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .a11yHeading(L("home.title"))
            settingsButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    /// 状态切换器：逐个验收四个状态的素材（ready / riding / approaching / arrived）
    private var stateSwitcher: some View {
        HStack(spacing: 8) {
            ForEach(MascotState.allCases, id: \.self) { s in
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        mascotState = s
                        manuallyOverridden = true
                    }
                } label: {
                    Text(s.badge)
                        .font(A11y.font(12, weight: .bold))
                        .foregroundStyle(displayState == s ? AppTheme.onAccentButton : AppTheme.textSecondary)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(displayState == s ? AppTheme.accent : AppTheme.card)
                        .clipShape(Capsule())
                        .frame(minHeight: A11y.minTapCompact)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("state.\(s.rawValue)")
                .accessibilityLabel(s.statusLine)
                .accessibilityAddTraits(displayState == s ? [.isSelected] : [])
                .accessibilityHint(L("home.stateHint"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var mascotHero: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                // 视频版主视觉：A2 是趴卧睡姿，160pt 用 scaledToFill 只剩大头，
                // 放大到 200pt 让「趴着睡」的完整姿态看得见
                MascotImageView(state: displayState, size: 190)
                    // 用固定尺寸的透明容器包住，测试按它的 frame 裁剪主视觉区域。
                    // 之前测试用硬编码坐标，首页布局一改就切偏（改标题位置那次就翻车了）。
                    .frame(width: 190, height: 190)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("mascot.hero")
                VStack(alignment: .leading, spacing: 10) {
                    Text(displayState.statusLine)
                        .font(A11y.font(15, weight: .semibold))
                        .foregroundStyle(AppTheme.onAccent)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(activeCount)")
                            .font(A11y.font(42, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.onAccent)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        // 竖排小字，避免「个目的地在守护中」被挤成两行
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("home.guarding"))
                                .font(A11y.font(13, weight: .medium))
                                .foregroundStyle(AppTheme.onAccent.opacity(0.9))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)
            // 状态指示条：4 段对应 4 个状态，当前状态高亮。
            HStack(spacing: 6) {
                ForEach(MascotState.allCases, id: \.self) { s in
                    Capsule()
                        .fill(displayState == s ? AppTheme.onAccent.opacity(0.9) : AppTheme.onAccent.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
            .padding(.horizontal, 18).padding(.bottom, 16)
        }
        .background(AppTheme.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: AppTheme.heroBottom.opacity(0.25), radius: 20, x: 0, y: 10)
    }

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("home.myDestinations")).font(A11y.font(18, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button { showAdd = true } label: {
                    Label(L("home.add"), systemImage: "plus")
                        .font(A11y.font(13, weight: .semibold)).foregroundStyle(AppTheme.accent)
                        .frame(minHeight: A11y.minTapCompact)
                }
                .accessibilityIdentifier("home.addButton")
            }
            ForEach(destinations) { dest in
                SwipeToDeleteRow(onDelete: { deleteTarget = dest }) {
                    destinationCard(dest)
                }
            }
            Button { showAdd = true } label: {
                HStack {
                    Image(systemName: "plus.circle.dashed").font(.system(size: 18))
                    Text(L("home.addDestination")).font(A11y.font(14, weight: .semibold))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                .foregroundStyle(AppTheme.textSecondary)
                .background(AppTheme.card.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
            }
            .accessibilityIdentifier("home.addDestinationButton")
        }
    }

    private func destinationCard(_ dest: Destination) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // 首行：图标 + 名称/地址 + 右上角开关（iOS 习惯把开关放在行尾）
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AppTheme.tint(for: dest.tintIndex).opacity(0.16)).frame(width: 46, height: 46)
                    Image(systemName: dest.symbol).font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(AppTheme.tint(for: dest.tintIndex))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(dest.name).font(A11y.font(16, weight: .bold))
                        .foregroundStyle(dest.isEnabled ? AppTheme.textPrimary : AppTheme.textTertiary)
                        .lineLimit(1)
                        .accessibilityIdentifier("dest.name.\(dest.id.uuidString)")
                        .accessibilityAddTraits(.isHeader)
                    if !dest.address.isEmpty {
                        Text(dest.address).font(A11y.font(12)).foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("dest.address.\(dest.id.uuidString)")
                    }
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(get: { dest.isEnabled },
                                         set: { v in dest.isEnabled = v; try? modelContext.save() }))
                    .labelsHidden().tint(AppTheme.accent)
                    .frame(width: 51) // 固定宽度，避免挤压左侧文字
                    // 注意：identifier 用 dest.switch. 前缀，避免与卡片的
                    // dest.card. 前缀混淆（SwiftUI 会把父级 identifier 下发给子元素）
                    .accessibilityIdentifier("dest.switch.\(dest.id.uuidString)")
                    .accessibilityLabel(dest.name)
                    .accessibilityValue(dest.isEnabled ? L("common.on") : L("common.off"))
            }
            // 元信息行：独占整行宽度，时段文字不再被挤压换行
            HStack(spacing: 8) {
                Text(dest.mode.title)
                    .font(A11y.font(11, weight: .semibold)).foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.14)).clipShape(Capsule())
                    .lineLimit(1)
                Text(windowText(dest))
                    .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                if dest.windowEnabled && dest.fallbackEnabled {
                    Image(systemName: "clock.badge.checkmark").font(.system(size: 11))
                        .foregroundStyle(AppTheme.info)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
        // 不给整卡加 opacity：SwipeToDeleteRow 底层有红色删除按钮，
        // 整卡半透明会让它透上来和开关重叠（用户 2026-11-30 反馈）。
        // 停用态的区分由文字颜色承担，卡片背景保持不透明。
        .contentShape(Rectangle())
        .onTapGesture { editing = dest }
        // ⚠️ 这里刻意 **不设** accessibilityIdentifier：
        // SwiftUI 会把父级 identifier 下发给所有子元素并覆盖它们，
        // 卡片一设 identifier，下面的开关就再也定位不到（实测确认）。
        // 卡片改为用「名称文本」定位；开关用自己的 dest.switch. 前缀。
        // 也刻意不加 .accessibilityElement(children:)——
        // .contain 同样会让容器吞掉子元素的 identifier，读屏用户反而找不到开关。
        .accessibilityHint(L("home.editHint"))
    }

    private func windowText(_ dest: Destination) -> String {
        guard dest.windowEnabled else { return L("home.allDay") }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(dest.weekdays.shortText) \(f.string(from: dest.windowStart))–\(f.string(from: dest.windowEnd))"
    }
}
