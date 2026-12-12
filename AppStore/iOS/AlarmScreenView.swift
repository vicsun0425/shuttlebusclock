import SwiftUI

/// 全屏提醒页：通知点击后进入，点「知道了」确认 / 稍后提醒 / 上滑关闭
struct AlarmScreenView: View {
    let alert: NotificationService.ArrivalAlert
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGSize = .zero
    @State private var pulse = false
    private let dismissThreshold: CGFloat = 130

    /// 主视觉距离数字：A11y.font 有 30pt 硬上限（适老规范），会把大字压小。
    /// 距离是这一页的核心数字，单独按可读性模式缩放、不设上限，才与放大后的按钮协调。
    private var heroFontSize: CGFloat { ThemeState.readable ? 104 : 88 }
    private var unitFontSize: CGFloat { ThemeState.readable ? 42 : 34 }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "2A1508"), Color(hex: "14100C"), AppTheme.Forced.bgTop],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            RadialGradient(colors: [AppTheme.Forced.accent.opacity(0.28), Color.clear],
                           center: .top, startRadius: 40, endRadius: 460)
                .scaleEffect(reduceMotion ? 1.0 : (pulse ? 1.12 : 1.0))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.9)
                    .repeatForever(autoreverses: true), value: pulse)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 20)
                alarmContent
                Spacer(minLength: 20)
                actionArea
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
            .offset(y: max(0, dragOffset.height))
        }
        .onAppear {
            pulse = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                AccessibilityNotification.Announcement(String(
                    format: L("alarm.announcement"),
                    String(format: "%.1f", alert.distanceKm))).post()
            }
        }
        .gesture(DragGesture()
            .onChanged { dragOffset = $0.translation }
            .onEnded { value in
                if value.translation.height > dismissThreshold {
                    acknowledgeAndClose()
                } else {
                    withAnimation(.spring()) { dragOffset = .zero }
                }
            })
    }

    /// 确认到站并关闭：统一收尾（停闹铃 + 清锁屏 + 清手表 + 撤销通知 + 落门闩）
    ///
    /// 知道了按钮、X 按钮、上滑手势三个出口都走这里。
    /// 之前只调 `PersistentAlertService.stop()`，锁屏卡片和手表距离还挂着 ——
    /// 用户看到的现象是「闹铃停了，但锁屏和手表还显示已到达」。
    ///
    /// ⚠️ `clearActiveAlert: false` 必须传：全屏页正在展示时直接把
    /// `activeAlert` 置 nil，会在 SwiftUI 拆 cover 的过程中触发断言崩溃。
    /// 正确顺序是「先 dismiss，下一拍再清」。
    private func acknowledgeAndClose() {
        TripCoordinator.shared.acknowledgeArrival(destinationID: alert.destinationID,
                                                  suppressToday: !alert.repeatAlert,
                                                  clearActiveAlert: false)
        withAnimation(.spring()) { dismiss() }
        DispatchQueue.main.async {
            NotificationService.shared.activeAlert = nil
        }
    }

    private var topBar: some View {
        HStack {
            Label(L("alarm.title"), systemImage: "bell.wave.fill")
                .font(A11y.font(19, weight: .bold)).foregroundStyle(AppTheme.Forced.accent)
            Spacer()
            Button {
                acknowledgeAndClose()
            } label: {
                Image(systemName: "xmark").font(A11y.font(19, weight: .bold))
                    .foregroundStyle(AppTheme.Forced.textSecondary)
                    // 点击区放大到 56pt（可读性模式 64pt），与整页放大后的比例匹配
                    .frame(width: ThemeState.readable ? 64 : 56,
                           height: ThemeState.readable ? 64 : 56)
                    .background(AppTheme.Forced.card).clipShape(Circle())
            }
            .accessibilityLabel(L("alarm.close"))
            .accessibilityIdentifier("alarm.closeButton")
        }.padding(.top, 20)
    }

    private var alarmContent: some View {
        VStack(spacing: 24) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "house.fill")
                            .font(A11y.font(26, weight: .bold))
                            .foregroundStyle(AppTheme.Forced.accent)
                        Text(alert.destinationName).font(A11y.font(26, weight: .bold))
                            .foregroundStyle(AppTheme.Forced.textPrimary)
                            .minimumScaleFactor(0.72).lineLimit(2)
                    }
                    Text(L("alarm.getOff")).font(A11y.font(17, weight: .medium))
                        .foregroundStyle(AppTheme.Forced.textSecondary)
                }
                Spacer()
                // 到站用 A6 笑眼开心图，与手表、锁屏卡片保持一致。
                // 之前用 mascot_alert 是「警觉」表情，到站了还一脸紧张，状态不对。
                //
                // ⚠️ 走 `MascotSlot.stillImage(for:)` 而不是写死文件名 ——
                // 素材换版时只改 MascotSlot 一处，这里自动跟上，
                // 不会出现「首页换了、全屏页还是旧的」。
                if let uiImage = bundledImage(MascotSlot.stillImage(for: .arrived)) {
                    Image(uiImage: uiImage).resizable().scaledToFill()
                        .frame(width: 116, height: 116).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1))
                }
            }.frame(height: 116)

            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.1f", alert.distanceKm))
                        .font(.system(size: heroFontSize, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5).lineLimit(1).foregroundStyle(AppTheme.Forced.textPrimary)
                    Text(L("km"))
                        .font(.system(size: unitFontSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.Forced.accent)
                }
                Text(L("alarm.distanceTo")).font(A11y.font(18)).foregroundStyle(AppTheme.Forced.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(String(format: L("alarm.accessibility.distance"), alert.distanceKm))

            HStack(spacing: 14) {
                Image(systemName: "waveform.path.ecg").font(A11y.font(28, weight: .bold))
                    .symbolEffect(.pulse)
                Text(L("alarm.vibrating")).font(A11y.font(20, weight: .bold))
                Spacer()
                Text(L("alarm.vibrate")).font(A11y.font(13, weight: .bold))
                    .foregroundStyle(AppTheme.Forced.onAccent).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(.black.opacity(0.15)).clipShape(Capsule())
            }
            .foregroundStyle(AppTheme.Forced.onAccent).padding(20)
            .background(AppTheme.Forced.accentGradient)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text(L("alarm.hint")).font(A11y.font(17)).foregroundStyle(AppTheme.Forced.textSecondary)
        }
    }

    private var actionArea: some View {
        VStack(spacing: 18) {
            // 上滑提示条已移除：它和下面的「知道了」按钮做的是同一件事
            // （都调 acknowledgeAndClose），两个并排会让用户以为是两个不同操作。
            // 上滑关页面手势本身仍保留（body 上的 DragGesture），
            // 显式按钮替代由「知道了」承担，符合 HIG 手势需有按钮替代的要求。
            Button {
                // 稍后提醒：停掉当前循环闹铃（手机 + 手表），5 分钟后由新通知再响。
                // 这里不调 acknowledgeArrival —— 用户没确认到站，只是延后，
                // 锁屏/手表内容保留，等下次提醒或真正确认时再清。
                // ⚠️ 走统一的 snoozeArrival：旧代码只停了手机，
                // 手表会继续震，两端行为不一致。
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
                    Image(systemName: "clock.arrow.circlepath").font(A11y.font(24))
                    Text(L("alarm.snooze")).font(A11y.font(23, weight: .semibold))
                }
                // 放大到 60pt 高（HIG 最小 44pt），让用户一眼能看到。
                .foregroundStyle(AppTheme.Forced.textPrimary).frame(maxWidth: .infinity, minHeight: 60)
                .padding(.vertical, 18).background(AppTheme.Forced.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(AppTheme.Forced.cardStroke, lineWidth: 1))
            }
            .accessibilityIdentifier("alarm.snoozeButton")

            // 明确的确认按钮：手表端已有「知道了」，手机端之前只能上滑关闭。
            // Apple HIG 要求手势有显式按钮替代，这里两者都提供。
            Button {
                acknowledgeAndClose()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(A11y.font(26))
                    Text(L("watch.gotIt")).font(A11y.font(26, weight: .bold))
                }
                .foregroundStyle(AppTheme.Forced.onAccent).frame(maxWidth: .infinity, minHeight: 64)
                .padding(.vertical, 20).background(AppTheme.Forced.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityIdentifier("alarm.gotItButton")
        }
        // 整体上移：给底部留出更大安全边距，按钮不再贴着屏幕最下沿。
        .padding(.bottom, 28)
    }
}
