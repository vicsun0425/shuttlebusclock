import SwiftUI

struct ContentView: View {
    @StateObject private var store = DestinationStore.shared
    @State private var selectedTab = 0
    @State private var showAlarm = false
    @State private var showAddPreview = false

    init() {
        // 截图/演示用：xcrun simctl launch ... com.vic.busalarm.verify -previewScreen alarm|settings|add
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-previewScreen"), i + 1 < args.count {
            switch args[i + 1] {
            case "alarm": _showAlarm = State(initialValue: true)
            case "settings": _selectedTab = State(initialValue: 1)
            case "add": _showAddPreview = State(initialValue: true)
            default: break
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView()
            }
            .tabItem {
                Label("目的地", systemImage: "mappin.and.ellipse")
            }
            .tag(0)

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape.fill")
            }
            .tag(1)
        }
        .tint(AppTheme.accent)
        .environmentObject(store)
        .fullScreenCover(isPresented: $showAlarm) {
            AlarmScreenView().environmentObject(store)
        }
        .sheet(isPresented: $showAddPreview) {
            NavigationStack {
                AddDestinationView { _ in }
                    .environmentObject(store)
            }
        }
        // 调试快跳：busalarm://settings / busalarm://alarm / busalarm://home
        .onOpenURL { url in
            switch url.host {
            case "settings": selectedTab = 1
            case "alarm": showAlarm = true
            default: selectedTab = 0
            }
        }
        // 时间兜底：首次请求权限后重排
        .task {
            let granted = await FallbackScheduler.shared.requestAuthorization()
            guard granted else { return }   // 权限未授权时不排程，避免静默失败
            await FallbackScheduler.shared.rescheduleAll(store.destinations,
                                                          globalEnabled: store.globalFallbackEnabled)
        }
        // 只在目的地或兜底开关变化时重排（避免滑块等值变化触发频繁重排）
        .onReceive(store.$destinations) { _ in rescheduleFallback() }
        .onReceive(store.$globalFallbackEnabled) { _ in rescheduleFallback() }
    }

    /// 重排兜底通知（带轻量防抖：合并同一 run loop 内的多次变化）
    private func rescheduleFallback() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1s
            await FallbackScheduler.shared.rescheduleAll(store.destinations,
                                                          globalEnabled: store.globalFallbackEnabled)
        }
    }
}
