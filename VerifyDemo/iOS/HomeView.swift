import SwiftUI
import SwiftData

struct HomeView: View {
    @EnvironmentObject var store: DestinationStore
    @State private var showAdd = false
    @State private var editing: Destination? = nil
    // 柴犬状态：正式版由定位/围栏驱动；演示可用 -mascot 参数或点击切换
    @State private var mascotState: MascotState = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-mascot"), i + 1 < args.count,
           let s = MascotState(rawValue: args[i + 1]) {
            return s
        }
        return .riding
    }()

    private var activeCount: Int { store.destinations.filter { $0.isEnabled }.count }

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    header
                    mascotHero
                    destinationSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .sheet(isPresented: $showAdd) {
            AddDestinationView { dest in store.add(dest) }
                .environmentObject(store)
        }
        .sheet(item: $editing) { dest in
            AddDestinationView(destination: dest) { updated in
                if let i = store.destinations.firstIndex(where: { $0.id == updated.id }) {
                    store.destinations[i] = updated
                }
            }
            .environmentObject(store)
        }
    }

    // MARK: - 顶部标题
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("我的通勤")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
            Text("睡过站？让小柴叫醒你")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 柴犬主视觉（状态驱动）
    private var mascotHero: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                // 点击柴犬演示状态切换（正式版由定位驱动）
                Button {
                    let all = MascotState.allCases
                    let current = all.firstIndex(of: mascotState) ?? 0
                    let next = (current + 1) % all.count
                    withAnimation(.spring(response: 0.4)) {
                        mascotState = all[next]
                    }
                } label: {
                    MascotImageView(state: mascotState, size: 132)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 10) {
                    Text(mascotState.statusLine)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(activeCount)")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("个目的地在守护中")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(18)

            // 四阶段进度条（纯装饰，进度已由状态文案表达）
            HStack(spacing: 6) {
                ForEach(MascotState.allCases, id: \.self) { s in
                    Capsule()
                        .fill(s == mascotState ? Color.white : Color.white.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(
            LinearGradient(colors: [AppTheme.accentDeep, AppTheme.accent],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: AppTheme.accentDeep.opacity(0.25), radius: 20, x: 0, y: 10)
    }

    // MARK: - 目的地列表
    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的目的地")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button { showAdd = true } label: {
                    Label("添加", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .accessibilityLabel("添加目的地")
            }

            ForEach(store.destinations) { dest in
                destinationCard(dest)
            }

            Button { showAdd = true } label: {
                HStack {
                    Image(systemName: "plus.circle.dashed")
                        .font(.system(size: 18))
                    Text("添加目的地")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(AppTheme.textSecondary)
                .background(AppTheme.card.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
            }
        }
    }

    private func destinationCard(_ dest: Destination) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppTheme.tint(for: dest.tintIndex).opacity(0.16))
                    .frame(width: 46, height: 46)
                Image(systemName: dest.symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(AppTheme.tint(for: dest.tintIndex))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(dest.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(dest.isEnabled ? AppTheme.textPrimary : AppTheme.textTertiary)
                Text(dest.address)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    modeTag(dest.mode)
                    Text("·").foregroundStyle(AppTheme.textTertiary)
                    Text(windowText(dest.window))
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.textTertiary)
                    if dest.window.enabled && dest.window.fallbackEnabled {
                        Text("·").foregroundStyle(AppTheme.textTertiary)
                        Image(systemName: "clock.badge.checkmark")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.info)
                            .accessibilityLabel("时间兜底已开启")
                    }
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { dest.isEnabled },
                set: { _ in store.toggle(dest) }
            ))
            .labelsHidden()
            .tint(AppTheme.accent)
        }
        .padding(14)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
        .opacity(dest.isEnabled ? 1 : 0.6)
        .contentShape(Rectangle())
        .onTapGesture { editing = dest }
    }

    private func modeTag(_ mode: AlertMode) -> some View {
        Text(mode.rawValue)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(mode == .strongOnly ? AppTheme.info : AppTheme.accent)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((mode == .strongOnly ? AppTheme.info : AppTheme.accent).opacity(0.14))
            .clipShape(Capsule())
    }

    private func windowText(_ window: CommuteWindow) -> String {
        guard window.enabled else { return "全天提醒" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(window.weekdays.shortText) \(f.string(from: window.start))–\(f.string(from: window.end))"
    }
}

#Preview {
    HomeView().environmentObject(DestinationStore.shared)
}
