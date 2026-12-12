import SwiftUI
import SwiftData

/// 关怀模式首页：状态卡 + 目的地大卡片 + 添加按钮。
/// 无柴犬插画、无状态胶囊，只保留实用信息。
struct CareHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Destination.createdAt, order: .reverse) private var destinations: [Destination]
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var trip = TripCoordinator.shared

    /// 由 NavigationStack 持有，齿轮按钮 push 设置页
    @Binding var path: [AppRoute]
    /// 添加/编辑：关怀模式用分步向导 sheet，不用原页面的 push
    /// 初始值接 DebugFlags.showAdd，方便冷启动直接截图向导（仅 Debug 构建生效）
    @State private var showAdd = DebugFlags.showAdd
    @State private var editing: Destination? = nil
    /// 左滑删除的确认对象（nil = 不弹确认框）
    @State private var deleteTarget: Destination? = nil

    private var activeCount: Int { destinations.filter { $0.isEnabled }.count }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    header
                    statusCard
                    if destinations.isEmpty {
                        emptyCard
                    } else {
                        ForEach(destinations) { dest in
                            SwipeToDeleteRow(onDelete: { deleteTarget = dest }) {
                                destinationCard(dest)
                            }
                        }
                    }
                    addButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAdd) {
            CareAddView { dest in
                modelContext.insert(dest)
                try? modelContext.save()
            }
            .environmentObject(settings)
        }
        .sheet(item: $editing) { dest in
            CareAddView(destination: dest) { _ in
                try? modelContext.save()
            }
            .environmentObject(settings)
        }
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

    /// 页头：标题 + 设置齿轮。
    /// 关怀模式之前没有设置入口 —— 用户一旦开了关怀模式就再也进不了设置页关掉它，
    /// 等于把自己锁死在这套界面里。这里补一个大号齿轮，和普通模式同一跳转。
    private var header: some View {
        HStack {
            Text(L("care.title"))
                .font(CareStyle.font(30, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Button { path.append(.settings) } label: {
                Image(systemName: "gearshape.fill")
                    .font(CareStyle.font(24, weight: .bold))
                    .foregroundStyle(AppTheme.onAccentButton)
                    .frame(width: CareStyle.tap, height: CareStyle.tap)
                    .background(AppTheme.accent)
                    .clipShape(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("settings.title"))
            .accessibilityHint(L("settings.openHint"))
            .accessibilityIdentifier("care.home.settingsButton")
        }
    }

    /// 状态卡：当前状态 + 守护数量（大字）
    private var statusCard: some View {
        CareCard(accent: true) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("care.status"))
                    .font(CareStyle.font(CareStyle.caption, weight: .medium))
                    .foregroundStyle(AppTheme.onAccent.opacity(0.85))
                Text(trip.state.badge)
                    .font(CareStyle.font(40, weight: .bold))
                    .foregroundStyle(AppTheme.onAccent)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(activeCount)")
                        .font(CareStyle.font(CareStyle.heroNumber, weight: .bold))
                        .foregroundStyle(AppTheme.onAccent)
                    Text(L("home.guarding"))
                        .font(CareStyle.font(CareStyle.body, weight: .semibold))
                        .foregroundStyle(AppTheme.onAccent.opacity(0.9))
                }
            }
        }
    }

    private var emptyCard: some View {
        CareCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("care.empty"))
                    .font(CareStyle.font(28, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(L("care.emptyHint"))
                    .font(CareStyle.font(CareStyle.caption))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }

    /// 目的地大卡片：名称 + 开关 + 时段摘要，点整卡编辑
    private func destinationCard(_ dest: Destination) -> some View {
        CareCard {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(dest.name)
                        .font(CareStyle.font(30, weight: .bold))
                        .foregroundStyle(dest.isEnabled ? AppTheme.textPrimary : AppTheme.textTertiary)
                        .lineLimit(2).minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(windowText(dest))
                        .font(CareStyle.font(CareStyle.caption))
                        // 停用态只降文字对比度，不给整卡加 opacity ——
                        // 整卡半透明会让 SwipeToDeleteRow 底层的红色删除按钮透上来，
                        // 和右侧「关」胶囊重叠（用户 2026-11-30 截图反馈）。
                        .foregroundStyle(dest.isEnabled
                                         ? AppTheme.textSecondary
                                         : AppTheme.textTertiary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                Button {
                    dest.isEnabled.toggle()
                    try? modelContext.save()
                } label: {
                    Text(dest.isEnabled ? L("common.on") : L("common.off"))
                        .font(CareStyle.font(20, weight: .bold))
                        .foregroundStyle(dest.isEnabled ? AppTheme.onStatus : AppTheme.textSecondary)
                        .frame(minWidth: 92, minHeight: 56)
                        .background(dest.isEnabled ? Color(AppTheme.success) : Color(AppTheme.card))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dest.name)
                .accessibilityValue(dest.isEnabled ? L("common.on") : L("common.off"))
            }
            .contentShape(Rectangle())
            .onTapGesture { editing = dest }
        }
    }

    private var addButton: some View {
        CareButton(L("home.addDestination"), systemImage: "plus.circle.fill", filled: true) {
            showAdd = true
        }
    }

    private func windowText(_ dest: Destination) -> String {
        let on = dest.isEnabled ? L("care.enabled") : L("care.disabled")
        guard dest.windowEnabled else { return "\(on) · \(L("care.allDay"))" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(on) · \(f.string(from: dest.windowStart))–\(f.string(from: dest.windowEnd))"
    }
}
