import SwiftUI
import SwiftData

struct SettingsView: View {
    @Query private var destinations: [Destination]
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @ObservedObject private var lang = LanguageManager.shared
    /// 观察主题修订号：切换可读性模式后本页立即重绘（字号/配色即时生效）
    @ObservedObject private var theme = ThemeState.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                content
                    .id(theme.revision)   // 可读性模式切换后重算字号与配色
                    .padding(20)
            }
        }
        // 标题进导航栏，左上角系统返回箭头自动带「返回」读屏标签
        .navigationTitle(L("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        // 导航栏背景与页面一致，避免系统给 toolbar 按钮加突兀的圆形底
        // 首页隐藏了导航栏，这里显式显示（返回箭头靠它）
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier("settings.page")
        // 读屏用户切到本页时播报页面标题，建立空间感
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                AccessibilityNotification.Announcement(L("settings.title")).post()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 18) {
            settingsGroup(title: "settings.accessibility", icon: "accessibility") {
                Toggle(isOn: Binding(
                    get: { settings.readabilityMode },
                    set: { settings.readabilityMode = $0 }
                )) {
                    Text(L("settings.readabilityMode")).font(A11y.font(14, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .tint(AppTheme.accent)
                .accessibilityIdentifier("settings.readabilityToggle")
                // 说明文字只给读屏用户听，界面上不显示
                // （普通 App 的设置项不会附带功能说明）
                .accessibilityHint(settings.readabilityMode
                                  ? L("settings.readabilityMode.on")
                                  : L("settings.readabilityMode.off"))
            }

            settingsGroup(title: "settings.alert", icon: "bell.badge.fill") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("settings.vibration")).font(A11y.font(14))
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Text("\(Int(settings.vibrationStrength * 100))%")
                            .font(A11y.font(14, weight: .bold)).foregroundStyle(AppTheme.accent)
                    }
                    Slider(value: $settings.vibrationStrength, in: 0...1).tint(AppTheme.accent)
                        .accessibilityIdentifier("settings.vibrationSlider")
                        .frame(minHeight: A11y.minTapCompact)
                    // 说明这个滑杆现在真的生效了（之前存了值但零消费点）
                    Text(L("settings.vibrationDesc")).font(A11y.font(11))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                Divider().background(AppTheme.cardStroke)
                Toggle(isOn: $settings.soundAssist) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("settings.soundAssist")).font(A11y.font(14, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(L("settings.soundAssistDesc")).font(A11y.font(11))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }.tint(AppTheme.accent)
                .accessibilityIdentifier("settings.soundToggle")
                Divider().background(AppTheme.cardStroke)
                Toggle(isOn: $settings.globalFallbackEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("settings.fallback")).font(A11y.font(14, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(L("settings.fallback.desc")).font(A11y.font(11))
                            .foregroundStyle(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.tint(AppTheme.accent)
                .accessibilityIdentifier("settings.fallbackToggle")
            }

            settingsGroup(title: "settings.language", icon: "globe") {
                Picker(L("settings.language"), selection: $lang.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.menu).tint(AppTheme.accent)
                .frame(minHeight: A11y.minTapCompact)
                .accessibilityIdentifier("settings.languagePicker")
            }

            settingsGroup(title: "settings.permissions", icon: "hand.raised.fill") {
                if location.needsAlwaysPermission {
                    Button { location.openSettings() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AppTheme.warning)
                            Text(L("settings.alwaysLocation")).font(A11y.font(13, weight: .medium))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(AppTheme.textTertiary)
                        }
                        .frame(minHeight: A11y.minTap)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("settings.alwaysLocationButton")
                    Divider().background(AppTheme.cardStroke)
                }
                statusRow(title: "settings.location", value: locationStatus,
                          ok: !location.needsAlwaysPermission)
                Divider().background(AppTheme.cardStroke)
                statusRow(title: "settings.notification", value: L("settings.on"), ok: true)
            }

            // ── 关于我们 ─────────────────────────────────
            // App Store Connect 必填「隐私政策 URL」和「技术支持 URL」，
            // 但那只解决了审核时的合规问题 —— 用户在 App 里点「隐私政策」
            // 没反应就是体验断裂。
            //
            // 这里同时放「常见问题」入口：用户在"到站没提醒"时第一反应是打开 App 找答案，
            // 只给网页 FAQ 的话，多数人会在应用商店留差评而不是看文档。
            settingsGroup(title: "settings.aboutGroup", icon: "info.circle.fill") {
                VStack(spacing: 0) {
                    NavigationLink {
                        AboutView()
                    } label: {
                        navRow(title: "about.aboutUs", icon: "app.dashed")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.aboutButton")

                    Divider().background(AppTheme.cardStroke)

                    NavigationLink {
                        FAQView()
                    } label: {
                        navRow(title: "about.faq", icon: "questionmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.faqButton")
                }
            }

            // 诊断入口：到站提醒链路涉及 5 个独立的系统能力，
            // 任何一环断了现象都是「没震动没铃声」，靠猜效率太低。
            //
            // ⚠️ **只在 Debug 构建显示**：
            // 「诊断」是典型的开发调试面板，在 App Store 上属于 Guideline 4.2
            // （最小功能）的风险区 —— 审核员看到会确认这是开发工具残留。
            // 而且里面有「立即测试」（会真的响铃+持续震动），
            // 审核员误触会持续噪音。
            //
            // Release（TestFlight/上架）构建里整个入口不存在。
            // 需要自检时用 Debug 构建装到真机。
            #if DEBUG
            settingsGroup(title: "diag.title", icon: "stethoscope") {
                NavigationLink {
                    DiagnosticsView(destinations: destinations)
                } label: {
                    HStack(spacing: 10) {
                        Text(L("diag.open")).font(A11y.font(13, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(AppTheme.textTertiary)
                    }
                    .frame(minHeight: A11y.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.diagnosticsButton")
            }
            #endif

            Text(L("settings.footer")).font(A11y.font(12))
                .foregroundStyle(AppTheme.textTertiary).frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(title: String, icon: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L(title), systemImage: icon)
                .font(A11y.font(14, weight: .semibold)).foregroundStyle(AppTheme.accent)
                .a11yHeading(L(title))
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    /// 导航行（带右箭头）
    private func navRow(title: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 20)
            Text(L(title)).font(A11y.font(13, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(AppTheme.textTertiary)
        }
        .frame(minHeight: A11y.minTap)
        .contentShape(Rectangle())
    }

    /// 状态行：颜色 + 形状图标双重编码，色弱用户也能分辨
    private func statusRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(L(title)).font(A11y.font(14))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ok ? AppTheme.success : AppTheme.warning)
                Text(value).font(A11y.font(13)).foregroundStyle(AppTheme.textSecondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(L(title))：\(value)")
    }

    private var locationStatus: String {
        switch location.authorizationStatus {
        case .authorizedAlways: return L("settings.location.always")
        case .authorizedWhenInUse: return L("settings.location.inUse")
        default: return L("settings.location.off")
        }
    }
}
