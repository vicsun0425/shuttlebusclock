import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: DestinationStore
    @StateObject private var location = LocationVerifier.shared
    @StateObject private var watch = WatchSender.shared
    @State private var showVerify = {
        CommandLine.arguments.contains("-showVerify")
    }()

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    Text("设置")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // 提醒
                    settingsGroup(title: "提醒", icon: "bell.badge.fill") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("震动强度")
                                    .font(.system(size: 14)).foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                Text("\(Int(store.vibrationStrength * 100))%")
                                    .font(.system(size: 14, weight: .bold)).foregroundStyle(AppTheme.accent)
                            }
                            Slider(value: $store.vibrationStrength, in: 0...1)
                                .tint(AppTheme.accent)
                        }
                        Divider().background(AppTheme.cardStroke)
                        Toggle(isOn: $store.soundAssist) {
                            Text("铃声辅助")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                        }.tint(AppTheme.accent)
                        Divider().background(AppTheme.cardStroke)
                        Toggle(isOn: $store.globalFallbackEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("时间兜底")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("地铁隧道定位失效时，到点仍提醒")
                                    .font(.system(size: 11)).foregroundStyle(AppTheme.textSecondary)
                            }
                        }.tint(AppTheme.accent)
                    }

                    // 无障碍
                    settingsGroup(title: "无障碍", icon: "accessibility") {
                        Toggle(isOn: $store.dynamicTypeBoost) {
                            Text("超大字号提醒")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                        }.tint(AppTheme.accent)
                    }

                    // 权限（定位提示从首页移入）
                    settingsGroup(title: "权限", icon: "hand.raised.fill") {
                        if !location.authorizationText.hasPrefix("4") {
                            Button {
                                location.requestAlwaysAuthorization()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(AppTheme.warning)
                                    Text("开启「始终定位」以启用后台提醒")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(AppTheme.textTertiary)
                                        .font(.system(size: 12))
                                }
                            }
                            .buttonStyle(.plain)
                            Divider().background(AppTheme.cardStroke)
                        }
                        statusRow(title: "定位", value: friendlyLocationStatus,
                                  ok: location.authorizationText.hasPrefix("4"))
                        Divider().background(AppTheme.cardStroke)
                        statusRow(title: "通知", value: "已开启", ok: true)
                        Divider().background(AppTheme.cardStroke)
                        statusRow(title: "手表", value: watch.watchReachable == "可达" ? "已连接" : "未连接",
                                  ok: watch.watchReachable == "可达")
                    }

                    Text("完全免费 · 纯本地运行 · 无需账号")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
                .padding(20)
            }
        }
        // 验证入口：仅 -showVerify 启动参数显示，正常用户看不到
        .fullScreenCover(isPresented: $showVerify) {
            VerifyView()
        }
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(title: String, icon: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    private func statusRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 14)).foregroundStyle(AppTheme.textPrimary)
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(ok ? AppTheme.success : AppTheme.warning).frame(width: 8, height: 8)
                Text(value).font(.system(size: 13)).foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var friendlyLocationStatus: String {
        if location.authorizationText.hasPrefix("4") { return "始终允许" }
        if location.authorizationText.hasPrefix("3") { return "仅使用期间" }
        return "未开启"
    }
}
