import SwiftUI

/// 全屏提醒页：模拟通知点击后进入的界面
struct AlarmScreenView: View {
    @EnvironmentObject var store: DestinationStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var distance: Double = 1.0
    @State private var isVibrating = true
    @State private var dragOffset: CGSize = .zero
    @State private var pulse = false

    private let dismissThreshold: CGFloat = 130

    var body: some View {
        ZStack {
            // 背景：随震动状态脉动的暖色光晕
            LinearGradient(colors: [
                Color(hex: "2A1508"), Color(hex: "14100C"), AppTheme.bgTop
            ], startPoint: .top, endPoint: .bottom).ignoresSafeArea()

            RadialGradient(colors: [AppTheme.accent.opacity(isVibrating ? 0.28 : 0.10),
                                    Color.clear],
                           center: .top, startRadius: 40, endRadius: 460)
                .scaleEffect(reduceMotion ? 1.0 : (pulse ? 1.12 : 1.0))
                .animation(reduceMotion ? nil :
                    .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                           value: pulse)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 20)
                alarmContent
                Spacer(minLength: 20)
                actionArea
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .offset(y: max(0, dragOffset.height))
        }
        .onAppear {
            pulse = true
            // 到站是高优先级事件：主动播报，VoiceOver / 朗读屏幕用户也能立刻知道
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                AccessibilityNotification.Announcement("快到站，请准备下车，距离目的地 1 公里").post()
            }
        }
        .gesture(
            DragGesture()
                .onChanged { dragOffset = $0.translation }
                .onEnded { value in
                    if value.translation.height > dismissThreshold {
                        withAnimation(.spring()) { dismiss() }
                    } else {
                        withAnimation(.spring()) { dragOffset = .zero }
                    }
                }
        )
    }

    // MARK: 顶部
    private var topBar: some View {
        HStack {
            Label("小柴叫你下车", systemImage: "bell.wave.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppTheme.accent)
            Spacer()
            Button {
                withAnimation(.spring()) { dismiss() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(AppTheme.card)
                    .clipShape(Circle())
            }
            .accessibilityLabel("关闭提醒")
        }
        .padding(.top, 16)
    }

    // MARK: 核心内容
    private var alarmContent: some View {
        VStack(spacing: 18) {
            // 惊醒的小柴（MiniMax 大图）+ 目的地
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "house.fill").foregroundStyle(AppTheme.accent)
                        Text("家").font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("快到了，准备下车").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                if let uiImage = bundledImage("mascot_alert") {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 84, height: 84)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1))
                }
            }
            .frame(height: 84)

            // 超大距离数字
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.1f", distance))
                        .font(.system(size: 96, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .shadow(color: AppTheme.accent.opacity(0.4), radius: 24)
                    Text("km")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.accent)
                }
                Text("距离目的地")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("距离目的地 \(String(format: "%.1f", distance)) 公里")

            // 震动状态高亮条
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 22, weight: .bold))
                    .symbolEffect(.pulse, isActive: isVibrating)
                Text(isVibrating ? "持续震动中" : "已暂停震动")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                if isVibrating {
                    Text(" Vibrate").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.15))
                        .clipShape(Capsule())
                }
            }
            .foregroundStyle(isVibrating ? Color.black : AppTheme.textSecondary)
            .padding(16)
            .background {
                if isVibrating {
                    AppTheme.accentGradient
                } else {
                    AppTheme.card
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: isVibrating ? AppTheme.accent.opacity(0.35) : .clear,
                    radius: 16, x: 0, y: 6)

            // 提示文字
            Text("准备好下车 · 别睡过站")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    // MARK: 操作区
    private var actionArea: some View {
        VStack(spacing: 14) {
            // 滑动关闭
            ZStack(alignment: .leading) {
                Capsule().fill(AppTheme.card)
                    .overlay(Capsule().stroke(AppTheme.cardStroke, lineWidth: 1))
                HStack(spacing: 6) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 14, weight: .bold))
                    Text("上滑关闭提醒")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(AppTheme.textSecondary)
                .padding(.leading, 72)

                Capsule().fill(AppTheme.accentGradient.opacity(0.9))
                    .frame(width: 54, height: 54)
                    .overlay(Image(systemName: "chevron.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black))
                    .offset(x: 6 + max(0, dragOffset.height) * 0.4)
            }
            .frame(height: 54)
            .animation(.spring(), value: dragOffset)
            .onTapGesture { withAnimation(.spring()) { dismiss() } }
            .accessibilityLabel("上滑关闭提醒")

            // 稍后提醒
            Button {
                withAnimation { isVibrating = false; distance += 0 }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("5 分钟后再提醒")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(AppTheme.cardStroke, lineWidth: 1))
            }
        }
    }
}
