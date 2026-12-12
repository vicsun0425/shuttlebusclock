import SwiftUI

/// 关怀模式设置页：响铃、震动、兜底三个大开关 + 关怀模式开关本身。
/// 复用 AppSettings，与原设置页数据完全共用。
struct CareSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var lang = LanguageManager.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    ringCard
                    vibrationCard
                    fallbackCard
                    languageCard
                    careModeCard
                }
                .padding(20)
            }
        }
        .navigationTitle(L("care.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    /// 铃声开关
    private var ringCard: some View {
        CareCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("care.ringSettings"))
                    .font(CareStyle.font(26, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                CareToggleRow(title: L("care.ring"), isOn: settings.soundAssist) {
                    settings.soundAssist.toggle()
                }
            }
        }
    }

    /// 震动强度：大按钮三档（弱/中/强），不用滑杆
    private var vibrationCard: some View {
        CareCard {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("care.vibration"))
                    .font(CareStyle.font(26, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                HStack(spacing: 12) {
                    ForEach(CareVibrationLevel.allCases) { level in
                        Button {
                            settings.vibrationStrength = level.value
                        } label: {
                            Text(level.label)
                                .font(CareStyle.font(22, weight: .bold))
                                .foregroundStyle(isSelected(level)
                                                 ? AppTheme.onStatus : AppTheme.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: CareStyle.tap)
                                .background(isSelected(level)
                                            ? Color(AppTheme.success) : Color(AppTheme.card))
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func isSelected(_ level: CareVibrationLevel) -> Bool {
        abs(settings.vibrationStrength - level.value) < 0.05
    }

    private var fallbackCard: some View {
        CareCard {
            CareToggleRow(title: L("add.fallback"), isOn: settings.globalFallbackEnabled) {
                settings.globalFallbackEnabled.toggle()
            }
        }
    }

    private var languageCard: some View {
        CareCard {
            HStack(spacing: 16) {
                Text(L("settings.language"))
                    .font(CareStyle.font(CareStyle.body, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Picker("", selection: $lang.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color(AppTheme.accent))
            }
            .frame(minHeight: CareStyle.tap)
        }
    }

    /// 关怀模式开关本身：关掉就回柴犬界面
    private var careModeCard: some View {
        CareCard {
            CareToggleRow(title: L("care.title"), isOn: settings.readabilityMode) {
                settings.readabilityMode.toggle()
            }
        }
    }
}

private enum CareVibrationLevel: CaseIterable, Identifiable {
    case weak, mid, strong
    var id: Self { self }
    var value: Double {
        switch self { case .weak: return 0.3; case .mid: return 0.65; case .strong: return 1.0 }
    }
    var label: String {
        switch self {
        case .weak: return L("care.level.weak")
        case .mid: return L("care.level.mid")
        case .strong: return L("care.level.strong")
        }
    }
}
