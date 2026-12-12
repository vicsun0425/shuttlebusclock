import SwiftUI

/// 关怀模式到站提醒页：大字「到站了」+ 距离 + 两个超大按钮。
/// 行为与普通 AlarmScreenView 完全一致：确认走统一收尾，稍后提醒停闹铃并排程。
struct CareAlarmView: View {
    let alert: NotificationService.ArrivalAlert
    @Environment(\.dismiss) private var dismiss

    private func acknowledgeAndClose() {
        TripCoordinator.shared.acknowledgeArrival(destinationID: alert.destinationID,
                                                  suppressToday: !alert.repeatAlert,
                                                  clearActiveAlert: false)
        withAnimation(.spring()) { dismiss() }
        DispatchQueue.main.async {
            NotificationService.shared.activeAlert = nil
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "2A1508"), Color(hex: "14100C"),
                                    AppTheme.Forced.bgTop],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 20)
                arrivedCard
                Spacer(minLength: 24)
                actionArea
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .onAppear {
            // 到站是大事件：关怀模式也播报，让读屏用户立刻知道
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                AccessibilityNotification.Announcement(
                    String(format: L("alarm.announcement"),
                           String(format: "%.1f", alert.distanceKm))).post()
            }
        }
    }

    private var arrivedCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(L("care.arrived"), systemImage: "checkmark.circle.fill")
                .font(CareStyle.font(28, weight: .bold))
                .foregroundStyle(AppTheme.Forced.accent)

            Text(alert.destinationName)
                .font(CareStyle.font(40, weight: .bold))
                .foregroundStyle(AppTheme.Forced.textPrimary)
                .lineLimit(2).minimumScaleFactor(0.65)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%.1f", alert.distanceKm))
                    .font(.system(size: 88, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.Forced.textPrimary)
                    .minimumScaleFactor(0.5).lineLimit(1)
                Text(L("km"))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.Forced.accent)
            }
            .frame(maxWidth: .infinity, alignment: .center)

            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg")
                    .font(CareStyle.font(28, weight: .bold))
                    .symbolEffect(.pulse)
                Text(L("alarm.vibrating"))
                    .font(CareStyle.font(CareStyle.body, weight: .bold))
            }
            .foregroundStyle(AppTheme.Forced.onAccent)
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [AppTheme.Forced.accent, AppTheme.Forced.accentDeep],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous))
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(AppTheme.Forced.card))
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous)
            .stroke(AppTheme.Forced.cardStroke, lineWidth: 1))
    }

    private var actionArea: some View {
        VStack(spacing: 16) {
            Button {
                TripCoordinator.shared.snoozeArrival(destinationID: alert.destinationID,
                                                     name: alert.destinationName,
                                                     distanceKm: alert.distanceKm,
                                                     repeatAlert: alert.repeatAlert,
                                                     clearActiveAlert: false)
                // ⚠️ **顺序很重要：先 dismiss，下一拍再清 activeAlert。**
                //
                // 反过来做（先置 nil 再 dismiss）会在 SwiftUI 拆除 cover 的过程中
                // 触发 `EnvironmentObject` 的断言崩溃（EXC_BREAKPOINT / SIGTRAP）——
                // 表现是 App 直接崩掉，不是"闪一下"。
                // 延后一拍让 dismiss 的动画与状态变更解耦。
                withAnimation { dismiss() }
                DispatchQueue.main.async {
                    NotificationService.shared.activeAlert = nil
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(CareStyle.font(28))
                    Text(L("care.later"))
                        .font(CareStyle.font(CareStyle.body, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(AppTheme.Forced.textPrimary)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: 76)
                .background(Color(AppTheme.Forced.card))
                .clipShape(RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("care.snoozeButton")

            Button {
                acknowledgeAndClose()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(CareStyle.font(30))
                    Text(L("care.gotIt"))
                        .font(CareStyle.font(28, weight: .bold))
                }
                .foregroundStyle(AppTheme.Forced.onAccent)
                .frame(maxWidth: .infinity, minHeight: 84)
                .background(LinearGradient(colors: [AppTheme.Forced.accent, AppTheme.Forced.accentDeep],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("care.gotItButton")
        }
    }
}
